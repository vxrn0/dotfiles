use std::collections::HashMap;
use std::env;
use std::fs::{self, OpenOptions};
use std::io::{BufRead, BufReader, Read, Write};
use std::net::{TcpListener, TcpStream};
use std::path::{Component, Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicU64, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, UNIX_EPOCH};

use flate2::write::GzEncoder;
use flate2::Compression;
use serde_json::{json, Value};

use crate::monaco::{home_dir, log_timing, now_epoch_ms, PORT};

const IDLE_TIMEOUT_MS: u64 = 180_000;
const MAX_FILES: usize = 5000;
const SKIP_DIRS: &[&str] = &[
    ".git",
    "node_modules",
    "target",
    ".next",
    "dist",
    "__pycache__",
];

struct State {
    root: PathBuf,
    colors_path: PathBuf,
    pending: Mutex<String>,
    gz_cache: Mutex<HashMap<String, Vec<u8>>>,
    active_requests: AtomicUsize,
    last_activity_ms: AtomicU64,
}

pub fn run() -> Result<(), String> {
    let root = home_dir().join(".local/share/monaco-editor");
    let colors_path = home_dir().join(".local/state/quickshell/user/generated/colors.json");
    let listener = TcpListener::bind(("127.0.0.1", PORT))
        .map_err(|e| format!("bind 127.0.0.1:{PORT}: {e}"))?;

    let state = Arc::new(State {
        root,
        colors_path,
        pending: Mutex::new(String::new()),
        gz_cache: Mutex::new(HashMap::new()),
        active_requests: AtomicUsize::new(0),
        last_activity_ms: AtomicU64::new(now_epoch_ms() as u64),
    });

    // Idle watcher thread
    let watcher_state = Arc::clone(&state);
    thread::spawn(move || loop {
        thread::sleep(Duration::from_secs(5));
        let active = watcher_state.active_requests.load(Ordering::SeqCst);
        let last = watcher_state.last_activity_ms.load(Ordering::SeqCst);
        let now = now_epoch_ms() as u64;
        if active == 0 && now.saturating_sub(last) >= IDLE_TIMEOUT_MS {
            std::process::exit(0);
        }
    });

    for incoming in listener.incoming() {
        let Ok(stream) = incoming else { continue };
        let st = Arc::clone(&state);
        thread::spawn(move || {
            st.active_requests.fetch_add(1, Ordering::SeqCst);
            st.last_activity_ms
                .store(now_epoch_ms() as u64, Ordering::SeqCst);
            handle_connection(stream, &st);
            st.last_activity_ms
                .store(now_epoch_ms() as u64, Ordering::SeqCst);
            st.active_requests.fetch_sub(1, Ordering::SeqCst);
        });
    }
    Ok(())
}

struct Request {
    method: String,
    pathname: String,
    raw_query: String,
    params: HashMap<String, String>,
    headers: HashMap<String, String>,
    body: Vec<u8>,
}

fn read_request(stream: &mut TcpStream) -> Option<Request> {
    let _ = stream.set_read_timeout(Some(Duration::from_secs(10)));
    let mut reader = BufReader::new(stream.try_clone().ok()?);
    let mut req_line = String::new();
    if reader.read_line(&mut req_line).ok()? == 0 {
        return None;
    }
    let mut parts = req_line.split_whitespace();
    let method = parts.next()?.to_string();
    let target = parts.next()?;

    let (pathname, raw_query) = match target.split_once('?') {
        Some((p, q)) => (p.to_string(), q.to_string()),
        None => (target.to_string(), String::new()),
    };
    let mut params = HashMap::new();
    if !raw_query.is_empty() {
        for pair in raw_query.split('&') {
            if pair.is_empty() {
                continue;
            }
            let (k, v) = pair.split_once('=').unwrap_or((pair, ""));
            params.insert(percent_decode(k), percent_decode(v));
        }
    }

    let mut headers = HashMap::new();
    loop {
        let mut line = String::new();
        if reader.read_line(&mut line).ok()? == 0 {
            break;
        }
        let trimmed = line.trim_end_matches(['\r', '\n']);
        if trimmed.is_empty() {
            break;
        }
        if let Some((k, v)) = trimmed.split_once(':') {
            headers.insert(k.trim().to_ascii_lowercase(), v.trim().to_string());
        }
    }

    let content_len: usize = headers
        .get("content-length")
        .and_then(|v| v.parse().ok())
        .unwrap_or(0);
    let mut body = vec![0u8; content_len];
    if content_len > 0 {
        reader.read_exact(&mut body).ok()?;
    }

    Some(Request {
        method,
        pathname,
        raw_query,
        params,
        headers,
        body,
    })
}

fn percent_decode(s: &str) -> String {
    let bytes = s.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'+' {
            out.push(b' ');
            i += 1;
        } else if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let (Some(h), Some(l)) = (hex_val(bytes[i + 1]), hex_val(bytes[i + 2])) {
                out.push((h << 4) | l);
                i += 3;
                continue;
            }
            out.push(bytes[i]);
            i += 1;
        } else {
            out.push(bytes[i]);
            i += 1;
        }
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn hex_val(b: u8) -> Option<u8> {
    match b {
        b'0'..=b'9' => Some(b - b'0'),
        b'a'..=b'f' => Some(b - b'a' + 10),
        b'A'..=b'F' => Some(b - b'A' + 10),
        _ => None,
    }
}

fn resolve_path(raw: &str) -> PathBuf {
    let p = Path::new(if raw.is_empty() { "." } else { raw });
    let abs = if p.is_absolute() {
        p.to_path_buf()
    } else {
        env::current_dir().unwrap_or_default().join(p)
    };
    let mut clean = PathBuf::new();
    for comp in abs.components() {
        match comp {
            Component::CurDir => {}
            Component::ParentDir => {
                clean.pop();
            }
            other => clean.push(other.as_os_str()),
        }
    }
    clean
}

fn mtime_ms(meta: &fs::Metadata) -> f64 {
    meta.modified()
        .ok()
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_secs_f64() * 1000.0)
        .unwrap_or(0.0)
}

fn write_response(
    stream: &mut TcpStream,
    status: u16,
    content_type: &str,
    extra_headers: &[(&str, String)],
    body: &[u8],
) {
    let reason = match status {
        200 => "OK",
        400 => "Bad Request",
        404 => "Not Found",
        500 => "Internal Server Error",
        _ => "OK",
    };
    let mut head = format!(
        "HTTP/1.1 {status} {reason}\r\nContent-Type: {content_type}\r\nContent-Length: {}\r\nConnection: close\r\n",
        body.len()
    );
    for (k, v) in extra_headers {
        head.push_str(&format!("{k}: {v}\r\n"));
    }
    head.push_str("\r\n");
    let _ = stream.write_all(head.as_bytes());
    let _ = stream.write_all(body);
}

fn write_json(stream: &mut TcpStream, status: u16, val: &Value, extra: &[(&str, String)]) {
    let body = serde_json::to_vec(val).unwrap_or_else(|_| b"{}".to_vec());
    write_response(stream, status, "application/json; charset=utf-8", extra, &body);
}

fn read_colors(path: &Path) -> (Value, f64) {
    let Ok(meta) = fs::metadata(path) else {
        return (Value::Null, 0.0);
    };
    let Ok(raw) = fs::read_to_string(path) else {
        return (Value::Null, 0.0);
    };
    let Ok(parsed) = serde_json::from_str::<Value>(&raw) else {
        return (Value::Null, 0.0);
    };
    (parsed, mtime_ms(&meta))
}

fn safe_hex<'a>(val: Option<&'a str>, fallback: &'a str) -> &'a str {
    match val {
        Some(s)
            if s.len() == 7
                && s.starts_with('#')
                && s.as_bytes()[1..].iter().all(|b| b.is_ascii_hexdigit()) =>
        {
            s
        }
        _ => fallback,
    }
}

fn run_git(args: &[&str], cwd: &Path) -> Option<String> {
    let out = Command::new("git")
        .args(args)
        .current_dir(cwd)
        .stderr(Stdio::null())
        .output()
        .ok()?;
    out.status
        .success()
        .then(|| String::from_utf8_lossy(&out.stdout).into_owned())
}

fn list_tree(dir: &Path) -> Result<Vec<Value>, std::io::Error> {
    let mut items: Vec<(bool, String, PathBuf, u64)> = Vec::new();
    for entry in fs::read_dir(dir)?.flatten() {
        let name = entry.file_name().to_string_lossy().into_owned();
        let full = entry.path();
        let is_dir = entry.file_type().map(|t| t.is_dir()).unwrap_or(false);
        let size = if is_dir {
            0
        } else {
            fs::metadata(&full).map(|m| m.len()).unwrap_or(0)
        };
        items.push((is_dir, name, full, size));
    }
    items.sort_by(|a, b| match (a.0, b.0) {
        (true, false) => std::cmp::Ordering::Less,
        (false, true) => std::cmp::Ordering::Greater,
        _ => a.1.to_lowercase().cmp(&b.1.to_lowercase()),
    });
    Ok(items
        .into_iter()
        .map(|(is_dir, name, full, size)| {
            json!({
                "name": name,
                "path": full.to_string_lossy(),
                "isDir": is_dir,
                "size": size,
            })
        })
        .collect())
}

fn list_all_files(root_dir: &Path) -> Vec<String> {
    if let Some(out) = run_git(
        &["ls-files", "--cached", "--others", "--exclude-standard"],
        root_dir,
    ) {
        return out
            .lines()
            .filter(|l| !l.is_empty())
            .take(MAX_FILES)
            .map(String::from)
            .collect();
    }
    if let Ok(out) = Command::new("rg")
        .args([
            "--files",
            "--hidden",
            "--glob",
            "!.git",
            "--glob",
            "!node_modules",
            "--glob",
            "!target",
        ])
        .current_dir(root_dir)
        .stderr(Stdio::null())
        .output()
    {
        if out.status.success() {
            return String::from_utf8_lossy(&out.stdout)
                .lines()
                .filter(|l| !l.is_empty())
                .take(MAX_FILES)
                .map(String::from)
                .collect();
        }
    }

    let mut results = Vec::new();
    walk_files(root_dir, root_dir, &mut results);
    results
}

fn walk_files(root: &Path, dir: &Path, out: &mut Vec<String>) {
    if out.len() >= MAX_FILES {
        return;
    }
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten() {
        if out.len() >= MAX_FILES {
            return;
        }
        let path = entry.path();
        if entry.file_type().map(|t| t.is_dir()).unwrap_or(false) {
            let name = entry.file_name();
            if SKIP_DIRS.iter().any(|s| name == *s) {
                continue;
            }
            walk_files(root, &path, out);
        } else if let Ok(rel) = path.strip_prefix(root) {
            out.push(rel.to_string_lossy().into_owned());
        }
    }
}

fn mime_type(path: &str) -> &'static str {
    match Path::new(path).extension().and_then(|e| e.to_str()) {
        Some("html") => "text/html; charset=utf-8",
        Some("js") => "text/javascript; charset=utf-8",
        Some("css") => "text/css; charset=utf-8",
        Some("json") | Some("map") => "application/json; charset=utf-8",
        Some("ttf") => "font/ttf",
        Some("svg") => "image/svg+xml",
        _ => "application/octet-stream",
    }
}

fn parse_diff_hunk(line: &str) -> Option<(u64, u64)> {
    let rest = line.strip_prefix("@@ ")?;
    let plus_pos = rest.find('+')?;
    let after_plus = &rest[plus_pos + 1..];
    let end = after_plus.find(' ')?;
    let spec = &after_plus[..end];
    if let Some((s, c)) = spec.split_once(',') {
        Some((s.parse().ok()?, c.parse().ok()?))
    } else {
        Some((spec.parse().ok()?, 1))
    }
}

fn handle_connection(mut stream: TcpStream, state: &State) {
    let Some(req) = read_request(&mut stream) else {
        return;
    };
    let q = resolve_path(req.params.get("path").map(String::as_str).unwrap_or("."));

    match (req.method.as_str(), req.pathname.as_str()) {
        ("POST", "/api/file") => {
            if let Some(parent) = q.parent() {
                if let Err(e) = fs::create_dir_all(parent) {
                    write_response(&mut stream, 500, "text/plain; charset=utf-8", &[], e.to_string().as_bytes());
                    return;
                }
            }
            match fs::write(&q, &req.body).and_then(|()| fs::metadata(&q)) {
                Ok(meta) => write_json(
                    &mut stream,
                    200,
                    &json!({ "ok": true, "mtimeMs": mtime_ms(&meta), "size": meta.len() }),
                    &[],
                ),
                Err(e) => {
                    let code = if e.kind() == std::io::ErrorKind::NotFound { 404 } else { 500 };
                    write_response(&mut stream, code, "text/plain; charset=utf-8", &[], e.to_string().as_bytes());
                }
            }
        }
        ("GET", "/api/file") => match fs::metadata(&q) {
            Ok(meta) if meta.is_dir() => match fs::read_dir(&q) {
                Ok(rd) => {
                    let list: Vec<String> = rd
                        .flatten()
                        .map(|d| {
                            let mut n = d.file_name().to_string_lossy().into_owned();
                            if d.file_type().map(|t| t.is_dir()).unwrap_or(false) {
                                n.push('/');
                            }
                            n
                        })
                        .collect();
                    write_json(&mut stream, 200, &json!(list), &[]);
                }
                Err(e) => write_response(&mut stream, 500, "text/plain; charset=utf-8", &[], e.to_string().as_bytes()),
            },
            Ok(meta) => match fs::read(&q) {
                Ok(bytes) => write_response(
                    &mut stream,
                    200,
                    "text/plain; charset=utf-8",
                    &[
                        ("x-file-mtime", format!("{}", mtime_ms(&meta))),
                        ("x-file-size", meta.len().to_string()),
                        ("cache-control", "no-store".to_string()),
                    ],
                    &bytes,
                ),
                Err(e) => write_response(&mut stream, 500, "text/plain; charset=utf-8", &[], e.to_string().as_bytes()),
            },
            Err(e) => {
                let code = if e.kind() == std::io::ErrorKind::NotFound { 404 } else { 500 };
                write_response(&mut stream, code, "text/plain; charset=utf-8", &[], e.to_string().as_bytes());
            }
        },
        ("GET", "/api/file/meta") => match fs::metadata(&q) {
            Ok(meta) => write_json(
                &mut stream,
                200,
                &json!({
                    "exists": true,
                    "isDir": meta.is_dir(),
                    "size": meta.len(),
                    "mtimeMs": mtime_ms(&meta),
                }),
                &[],
            ),
            Err(_) => write_json(&mut stream, 200, &json!({ "exists": false }), &[]),
        },
        ("GET", "/api/tree") => match list_tree(&q) {
            Ok(entries) => write_json(
                &mut stream,
                200,
                &json!({ "path": q.to_string_lossy(), "entries": entries }),
                &[],
            ),
            Err(e) => write_json(&mut stream, 404, &json!({ "error": e.to_string() }), &[]),
        },
        ("GET", "/api/files") => {
            let root_dir = resolve_path(req.params.get("root").map(String::as_str).unwrap_or("."));
            let files = list_all_files(&root_dir);
            write_json(
                &mut stream,
                200,
                &json!({ "root": root_dir.to_string_lossy(), "files": files }),
                &[],
            );
        }
        ("POST", "/api/fs/create") => {
            let is_dir = req.params.get("type").map(String::as_str) == Some("dir");
            let res = if is_dir {
                fs::create_dir_all(&q)
            } else {
                if let Some(p) = q.parent() {
                    let _ = fs::create_dir_all(p);
                }
                OpenOptions::new().write(true).create_new(true).open(&q).map(|_| ())
            };
            match res {
                Ok(()) => write_json(
                    &mut stream,
                    200,
                    &json!({ "ok": true, "path": q.to_string_lossy() }),
                    &[],
                ),
                Err(e) => write_json(&mut stream, 400, &json!({ "error": e.to_string() }), &[]),
            }
        }
        ("POST", "/api/fs/rename") => {
            let parsed: Result<Value, _> = serde_json::from_slice(&req.body);
            match parsed {
                Ok(v) => {
                    let from = v.get("from").and_then(Value::as_str).unwrap_or("");
                    let to = v.get("to").and_then(Value::as_str).unwrap_or("");
                    let src = resolve_path(from);
                    let dst = resolve_path(to);
                    if let Some(p) = dst.parent() {
                        let _ = fs::create_dir_all(p);
                    }
                    match fs::rename(&src, &dst) {
                        Ok(()) => write_json(
                            &mut stream,
                            200,
                            &json!({ "ok": true, "from": src.to_string_lossy(), "to": dst.to_string_lossy() }),
                            &[],
                        ),
                        Err(e) => write_json(&mut stream, 400, &json!({ "error": e.to_string() }), &[]),
                    }
                }
                Err(e) => write_json(&mut stream, 400, &json!({ "error": e.to_string() }), &[]),
            }
        }
        ("POST", "/api/fs/delete") => {
            let res = if q.is_dir() {
                fs::remove_dir_all(&q)
            } else {
                fs::remove_file(&q)
            };
            match res {
                Ok(()) => write_json(&mut stream, 200, &json!({ "ok": true }), &[]),
                Err(e) => write_json(&mut stream, 400, &json!({ "error": e.to_string() }), &[]),
            }
        }
        ("GET", "/api/git") => {
            let dir = if q.is_dir() {
                q.as_path()
            } else {
                q.parent().unwrap_or(Path::new("."))
            };
            let Some(root_str) = run_git(&["rev-parse", "--show-toplevel"], dir) else {
                write_json(&mut stream, 200, &json!({ "repo": false }), &[]);
                return;
            };
            let root = root_str.trim().to_string();
            let root_path = Path::new(&root);
            let branch = run_git(&["rev-parse", "--abbrev-ref", "HEAD"], root_path)
                .unwrap_or_default()
                .trim()
                .to_string();
            let out = run_git(&["status", "--porcelain=v1", "--untracked-files=all"], root_path)
                .unwrap_or_default();
            let files: Vec<Value> = out
                .lines()
                .filter(|l| l.len() >= 4)
                .map(|l| {
                    let code = l[..2].trim();
                    let p = l[3..].split(" -> ").last().unwrap_or("");
                    json!({ "code": code, "path": p })
                })
                .collect();
            write_json(
                &mut stream,
                200,
                &json!({ "root": root, "branch": branch, "files": files }),
                &[],
            );
        }
        ("GET", "/api/git/diff") => {
            let mut added: Vec<u64> = Vec::new();
            let mut removed: Vec<u64> = Vec::new();
            if let Some(parent) = q.parent() {
                if let Some(root_str) = run_git(&["rev-parse", "--show-toplevel"], parent) {
                    let root = Path::new(root_str.trim());
                    if let Ok(rel) = q.strip_prefix(root) {
                        if let Some(out) = run_git(
                            &["diff", "-U0", "--no-color", "--", &rel.to_string_lossy()],
                            root,
                        ) {
                            for line in out.lines() {
                                if let Some((start, count)) = parse_diff_hunk(line) {
                                    for i in 0..count {
                                        added.push(start + i);
                                    }
                                    if count == 0 {
                                        removed.push(start.max(1));
                                    }
                                }
                            }
                        }
                    }
                }
            }
            write_json(
                &mut stream,
                200,
                &json!({ "added": added, "removed": removed }),
                &[],
            );
        }
        ("GET", "/api/git/show") => {
            let content = q.parent().and_then(|parent| {
                let root_str = run_git(&["rev-parse", "--show-toplevel"], parent)?;
                let root = Path::new(root_str.trim());
                let rel = q.strip_prefix(root).ok()?;
                run_git(&["show", &format!("HEAD:{}", rel.to_string_lossy())], root)
            });
            match content {
                Some(c) => write_response(
                    &mut stream,
                    200,
                    "text/plain; charset=utf-8",
                    &[("cache-control", "no-store".to_string())],
                    c.as_bytes(),
                ),
                None => write_response(&mut stream, 404, "text/plain; charset=utf-8", &[], b""),
            }
        }
        ("POST", "/api/open") => {
            if let Ok(mut pending) = state.pending.lock() {
                *pending = q.to_string_lossy().into_owned();
            }
            write_response(&mut stream, 200, "text/plain; charset=utf-8", &[], b"ok");
        }
        ("GET", "/api/open") => {
            let p = state
                .pending
                .lock()
                .map(|mut g| std::mem::take(&mut *g))
                .unwrap_or_default();
            write_json(&mut stream, 200, &json!({ "path": p }), &[]);
        }
        ("GET", "/api/timing") => {
            let ms = req.params.get("ms").map(String::as_str).unwrap_or("");
            log_timing(&format!("ready {ms}ms"));
            write_response(&mut stream, 200, "text/plain; charset=utf-8", &[], b"ok");
        }
        ("GET", "/api/home") => {
            write_json(
                &mut stream,
                200,
                &json!({ "home": home_dir().to_string_lossy() }),
                &[],
            );
        }
        ("GET", "/api/theme") => {
            let (colors, mt) = read_colors(&state.colors_path);
            write_json(
                &mut stream,
                200,
                &json!({ "colors": colors, "mtimeMs": mt }),
                &[("cache-control", "no-store".to_string())],
            );
        }
        ("GET", "/favicon.svg") => {
            let (colors, _) = read_colors(&state.colors_path);
            let bg = safe_hex(colors.get("surface_container").and_then(Value::as_str), "#271d1b");
            let border = safe_hex(colors.get("outline_variant").and_then(Value::as_str), "#53433f");
            let fg = safe_hex(colors.get("primary").and_then(Value::as_str), "#ffb5a0");
            let accent = safe_hex(colors.get("tertiary").and_then(Value::as_str), "#d8c58d");
            let svg = format!(
                r##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32"><rect x="1" y="1" width="30" height="30" rx="7" fill="{bg}" stroke="{border}" stroke-width="1.5"/><path d="M11.5 10.5L6.5 16l5 5.5M20.5 10.5l5 5.5-5 5.5" fill="none" stroke="{fg}" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"/><path d="M17.5 9.5l-3 13" fill="none" stroke="{accent}" stroke-width="2.3" stroke-linecap="round"/></svg>"##
            );
            write_response(
                &mut stream,
                200,
                "image/svg+xml",
                &[("cache-control", "no-store".to_string())],
                svg.as_bytes(),
            );
        }
        _ => {
            let rel_path = if req.pathname == "/" {
                "/index.html"
            } else {
                req.pathname.as_str()
            };
            if rel_path == "/index.html" {
                let search = if req.raw_query.is_empty() {
                    String::new()
                } else {
                    format!("?{}", req.raw_query)
                };
                log_timing(&format!("index {search}"));
            }
            let file_path = state.root.join(rel_path.trim_start_matches('/'));
            let Ok(buf) = fs::read(&file_path) else {
                write_response(&mut stream, 404, "text/plain; charset=utf-8", &[], b"not found");
                return;
            };
            let ct = mime_type(rel_path);
            if rel_path.starts_with("/vs/") {
                let accepts_gzip = req
                    .headers
                    .get("accept-encoding")
                    .map(|v| v.contains("gzip"))
                    .unwrap_or(false);
                if accepts_gzip {
                    let gz = {
                        let mut cache = state.gz_cache.lock().unwrap();
                        if let Some(hit) = cache.get(rel_path) {
                            hit.clone()
                        } else {
                            let mut enc = GzEncoder::new(Vec::new(), Compression::fast());
                            let _ = enc.write_all(&buf);
                            let compressed = enc.finish().unwrap_or_default();
                            cache.insert(rel_path.to_string(), compressed.clone());
                            compressed
                        }
                    };
                    write_response(
                        &mut stream,
                        200,
                        ct,
                        &[
                            ("cache-control", "public, max-age=31536000, immutable".to_string()),
                            ("content-encoding", "gzip".to_string()),
                            ("vary", "accept-encoding".to_string()),
                        ],
                        &gz,
                    );
                    return;
                }
                write_response(
                    &mut stream,
                    200,
                    ct,
                    &[("cache-control", "public, max-age=31536000, immutable".to_string())],
                    &buf,
                );
                return;
            }
            write_response(
                &mut stream,
                200,
                ct,
                &[("cache-control", "no-store".to_string())],
                &buf,
            );
        }
    }
}
