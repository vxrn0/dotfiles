mod server;

use std::env;
use std::fs::{self, OpenOptions};
use std::io::{Read, Write};
use std::net::{SocketAddr, TcpStream};
use std::os::unix::fs::symlink;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use serde_json::Value;

pub const PORT: u16 = 8765;

pub fn home_dir() -> PathBuf {
    PathBuf::from(env::var("HOME").unwrap_or_default())
}

pub fn now_epoch_ms() -> u128 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis())
        .unwrap_or(0)
}

pub fn log_timing(what: &str) {
    let log_path = home_dir().join(".local/state/monaco-editor/timing.log");
    if let Some(parent) = log_path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    if let Ok(mut f) = OpenOptions::new().create(true).append(true).open(&log_path) {
        let _ = writeln!(f, "{} {what}", now_epoch_ms());
    }
}

pub fn percent_encode(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for &b in s.as_bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(b as char);
            }
            _ => out.push_str(&format!("%{:02X}", b)),
        }
    }
    out
}

fn find_monaco_modules() -> Option<PathBuf> {
    let home = home_dir();
    let mut candidates: Vec<PathBuf> = Vec::new();
    if let Ok(out) = Command::new("npm")
        .args(["root", "-g"])
        .stderr(Stdio::null())
        .output()
    {
        if out.status.success() {
            let p = String::from_utf8_lossy(&out.stdout).trim().to_string();
            if !p.is_empty() {
                candidates.push(PathBuf::from(p));
            }
        }
    }
    candidates.push(home.join(".local/node/lib/node_modules"));
    candidates.push(home.join(".local/lib/node_modules"));
    candidates.push(PathBuf::from("/usr/lib/node_modules"));

    candidates
        .into_iter()
        .find(|c| c.join("monaco-editor/min/vs/loader.js").is_file())
}

fn server_alive() -> bool {
    let addr: SocketAddr = ([127, 0, 0, 1], PORT).into();
    let Ok(mut stream) = TcpStream::connect_timeout(&addr, Duration::from_millis(120)) else {
        return false;
    };
    let _ = stream.set_read_timeout(Some(Duration::from_millis(200)));
    let _ = stream.write_all(b"GET /api/home HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n");
    let mut buf = [0u8; 32];
    stream.read(&mut buf).map(|n| n > 0).unwrap_or(false)
}

fn post_open(encoded_path: &str) {
    let addr: SocketAddr = ([127, 0, 0, 1], PORT).into();
    if let Ok(mut stream) = TcpStream::connect_timeout(&addr, Duration::from_millis(300)) {
        let req = format!(
            "POST /api/open?path={encoded_path} HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        );
        let _ = stream.write_all(req.as_bytes());
        let mut sink = [0u8; 128];
        let _ = stream.read(&mut sink);
    }
}

fn focus_existing_monaco_window() -> bool {
    let Ok(out) = Command::new("hyprctl")
        .args(["clients", "-j"])
        .stderr(Stdio::null())
        .output()
    else {
        return false;
    };
    if !out.status.success() {
        return false;
    }
    let Ok(clients) = serde_json::from_slice::<Value>(&out.stdout) else {
        return false;
    };
    let Some(arr) = clients.as_array() else {
        return false;
    };
    for c in arr {
        let title = c.get("title").and_then(Value::as_str).unwrap_or("");
        if title.starts_with("monaco") {
            if let Some(addr) = c.get("address").and_then(Value::as_str) {
                let _ = Command::new("hyprctl")
                    .args(["dispatch", "focuswindow", &format!("address:{addr}")])
                    .stdout(Stdio::null())
                    .stderr(Stdio::null())
                    .status();
                return true;
            }
        }
    }
    false
}

fn launch_editor(file_arg: Option<String>) -> i32 {
    log_timing("launch");

    let dir = home_dir().join(".local/share/monaco-editor");
    let Some(modules) = find_monaco_modules() else {
        eprintln!("monaco: monaco-editor is not installed, run: npm install -g monaco-editor");
        return 1;
    };

    let vs_src = modules.join("monaco-editor/min/vs");
    let vs_dst = dir.join("vs");
    let _ = fs::remove_file(&vs_dst);
    let _ = symlink(&vs_src, &vs_dst);

    if !server_alive() {
        let exe = env::current_exe().unwrap_or_else(|_| PathBuf::from("dots"));
        let _ = Command::new(exe)
            .args(["monaco", "serve"])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn();
        for _ in 0..50 {
            if server_alive() {
                break;
            }
            thread::sleep(Duration::from_millis(50));
        }
    }

    let enc = file_arg.map(|f| {
        let abs = fs::canonicalize(&f).unwrap_or_else(|_| {
            let p = Path::new(&f);
            if p.is_absolute() {
                p.to_path_buf()
            } else {
                env::current_dir().unwrap_or_default().join(p)
            }
        });
        let encoded = percent_encode(&abs.to_string_lossy());
        post_open(&encoded);
        encoded
    });

    if focus_existing_monaco_window() {
        return 0;
    }

    let url = match enc {
        Some(e) => format!("http://127.0.0.1:{PORT}/?file={e}"),
        None => format!("http://127.0.0.1:{PORT}"),
    };

    let launched = Command::new("zen-browser")
        .arg(&url)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .is_ok();
    if !launched {
        let _ = Command::new("flatpak")
            .args(["run", "app.zen_browser.zen", &url])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn();
    }
    0
}

pub fn run_args(args: &[String]) -> i32 {
    let arg1 = args.first().cloned();
    if arg1.as_deref() == Some("serve") {
        if let Err(e) = server::run() {
            eprintln!("dots monaco: {e}");
            return 1;
        }
        0
    } else {
        launch_editor(arg1)
    }
}
