use std::collections::HashSet;
use std::env;
use std::fs::{self, File};
use std::io::Read;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

use serde_json::Value;

const IMAGE_MAGIC_PREFIXES: &[&[u8]] = &[
    b"\x89PNG\r\n\x1a\n",
    b"\xff\xd8\xff",
    b"GIF87a",
    b"GIF89a",
    b"BM",
];

fn is_valid_image(path: &Path) -> bool {
    let Ok(meta) = fs::metadata(path) else {
        return false;
    };
    if meta.len() < 16 {
        return false;
    }
    let Ok(mut file) = File::open(path) else {
        return false;
    };
    let mut buf = [0u8; 64];
    let Ok(n) = file.read(&mut buf) else {
        return false;
    };
    let head = &buf[..n];

    if IMAGE_MAGIC_PREFIXES.iter().any(|p| head.starts_with(p)) {
        return true;
    }
    if head.len() >= 12 && &head[..4] == b"RIFF" && &head[8..12] == b"WEBP" {
        return true;
    }
    let trimmed = head
        .iter()
        .position(|b| !b.is_ascii_whitespace())
        .map(|i| &head[i..])
        .unwrap_or(&[]);
    trimmed.starts_with(b"<svg") || trimmed.starts_with(b"<?xml")
}

fn atomic_replace(src_tmp: &Path, dst: &Path) -> Result<(), std::io::Error> {
    if let Some(parent) = dst.parent() {
        fs::create_dir_all(parent)?;
    }
    fs::rename(src_tmp, dst)
}

fn tmp_path(target: &Path) -> PathBuf {
    let mut os = target.as_os_str().to_os_string();
    os.push(format!(".tmp.{}", std::process::id()));
    PathBuf::from(os)
}

fn curl_fetch_to_file(url: &str, dst: &Path, timeout_secs: u64) -> bool {
    Command::new("curl")
        .args([
            "-4",
            "-fsSL",
            "--max-time",
            &timeout_secs.to_string(),
            "-A",
            "Mozilla/5.0",
            "-o",
        ])
        .arg(dst)
        .arg(url)
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

fn curl_fetch_bytes(url: &str, timeout_secs: u64) -> Option<Vec<u8>> {
    let out = Command::new("curl")
        .args([
            "-4",
            "-fsSL",
            "--max-time",
            &timeout_secs.to_string(),
            "-A",
            "Mozilla/5.0",
            url,
        ])
        .stderr(Stdio::null())
        .output()
        .ok()?;
    out.status.success().then_some(out.stdout)
}

fn download_image(url: &str, target: &Path) -> bool {
    let tmp = tmp_path(target);
    if let Some(parent) = target.parent() {
        if fs::create_dir_all(parent).is_err() {
            return false;
        }
    }
    let ok = curl_fetch_to_file(url, &tmp, 12)
        && is_valid_image(&tmp)
        && atomic_replace(&tmp, target).is_ok();
    let _ = fs::remove_file(&tmp);
    ok
}

fn percent_decode_bytes(s: &str) -> Vec<u8> {
    let bytes = s.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let (Some(hi), Some(lo)) = (hex_val(bytes[i + 1]), hex_val(bytes[i + 2])) {
                out.push((hi << 4) | lo);
                i += 3;
                continue;
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    out
}

fn hex_val(b: u8) -> Option<u8> {
    match b {
        b'0'..=b'9' => Some(b - b'0'),
        b'a'..=b'f' => Some(b - b'a' + 10),
        b'A'..=b'F' => Some(b - b'A' + 10),
        _ => None,
    }
}

fn percent_encode_query(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for &b in s.as_bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(b as char);
            }
            b' ' => out.push('+'),
            _ => out.push_str(&format!("%{:02X}", b)),
        }
    }
    out
}

fn base64_decode(input: &str) -> Option<Vec<u8>> {
    let mut out = Vec::with_capacity(input.len() * 3 / 4);
    let mut buf: u32 = 0;
    let mut bits: u8 = 0;
    for b in input.bytes() {
        if b.is_ascii_whitespace() {
            continue;
        }
        if b == b'=' {
            break;
        }
        let val = match b {
            b'A'..=b'Z' => b - b'A',
            b'a'..=b'z' => b - b'a' + 26,
            b'0'..=b'9' => b - b'0' + 52,
            b'+' | b'-' => 62,
            b'/' | b'_' => 63,
            _ => return None,
        };
        buf = (buf << 6) | (val as u32);
        bits += 6;
        if bits >= 8 {
            bits -= 8;
            out.push(((buf >> bits) & 0xff) as u8);
        }
    }
    Some(out)
}

fn handle_url(src: &str, target: &Path) -> i32 {
    if src.starts_with("file://") || src.starts_with('/') {
        let raw_path = if let Some(rest) = src.strip_prefix("file://") {
            let no_query = rest.split(['?', '#']).next().unwrap_or(rest);
            if let Some(after_host) = no_query.strip_prefix("localhost") {
                after_host
            } else if no_query.starts_with('/') {
                no_query
            } else if let Some(idx) = no_query.find('/') {
                &no_query[idx..]
            } else {
                no_query
            }
        } else {
            src
        };
        let decoded = String::from_utf8_lossy(&percent_decode_bytes(raw_path)).into_owned();
        let local_path = Path::new(&decoded);

        let target_ok = is_valid_image(target);
        let src_meta = fs::metadata(local_path).ok().filter(|m| m.is_file() && m.len() > 0);
        if target_ok {
            let Some(sm) = &src_meta else {
                return 0;
            };
            if let (Ok(st), Ok(tm)) = (sm.modified(), fs::metadata(target).and_then(|m| m.modified()))
            {
                if st <= tm {
                    return 0;
                }
            } else {
                return 0;
            }
        }

        if src_meta.is_none() {
            return 1;
        }

        let tmp = tmp_path(target);
        if let Some(parent) = target.parent() {
            if fs::create_dir_all(parent).is_err() {
                return 1;
            }
        }
        let ok = fs::copy(local_path, &tmp).is_ok()
            && is_valid_image(&tmp)
            && atomic_replace(&tmp, target).is_ok();
        let _ = fs::remove_file(&tmp);
        return if ok { 0 } else { 1 };
    }

    if let Some(rest) = src.strip_prefix("data:") {
        if is_valid_image(target) {
            return 0;
        }
        let Some((header, payload)) = rest.split_once(',') else {
            return 1;
        };
        if payload.is_empty() {
            return 1;
        }
        let raw = if header.contains(";base64") {
            match base64_decode(payload) {
                Some(b) => b,
                None => return 1,
            }
        } else {
            percent_decode_bytes(payload)
        };
        let tmp = tmp_path(target);
        if let Some(parent) = target.parent() {
            if fs::create_dir_all(parent).is_err() {
                return 1;
            }
        }
        let ok = fs::write(&tmp, &raw).is_ok()
            && is_valid_image(&tmp)
            && atomic_replace(&tmp, target).is_ok();
        let _ = fs::remove_file(&tmp);
        return if ok { 0 } else { 1 };
    }

    if src.starts_with("http://") || src.starts_with("https://") {
        if is_valid_image(target) {
            return 0;
        }
        return if download_image(src, target) { 0 } else { 1 };
    }

    1
}

fn norm_text(s: &str) -> String {
    let lower = s.to_lowercase();
    let mut stripped = String::with_capacity(lower.len());
    let mut paren_depth: u32 = 0;
    let mut bracket_depth: u32 = 0;
    for ch in lower.chars() {
        match ch {
            '(' => paren_depth += 1,
            ')' if paren_depth > 0 => {
                paren_depth -= 1;
                stripped.push(' ');
            }
            '[' => bracket_depth += 1,
            ']' if bracket_depth > 0 => {
                bracket_depth -= 1;
                stripped.push(' ');
            }
            _ if paren_depth > 0 || bracket_depth > 0 => {}
            c if c.is_alphanumeric() || c == '_' => stripped.push(c),
            _ => stripped.push(' '),
        }
    }
    stripped.split_whitespace().collect::<Vec<_>>().join(" ")
}

fn token_match(query: &str, candidate: &str) -> bool {
    let nq = norm_text(query);
    let nc = norm_text(candidate);
    if nq.is_empty() || nc.is_empty() {
        return false;
    }
    if nc.contains(&nq) || nq.contains(&nc) {
        return true;
    }
    let qt: HashSet<&str> = nq.split_whitespace().collect();
    let ct: HashSet<&str> = nc.split_whitespace().collect();
    if qt.is_empty() || ct.is_empty() {
        return false;
    }
    let common = qt.intersection(&ct).count();
    (common as f64 / qt.len() as f64) >= 0.5
}

fn search_deezer(artist: &str, title: &str, album: &str) -> Option<String> {
    let q = [artist, title]
        .into_iter()
        .filter(|s| !s.is_empty())
        .collect::<Vec<_>>()
        .join(" ");
    let url = format!(
        "https://api.deezer.com/search?q={}&limit=5",
        percent_encode_query(&q)
    );
    let raw = curl_fetch_bytes(&url, 6)?;
    let data: Value = serde_json::from_slice(&raw).ok()?;
    for item in data.get("data")?.as_array()? {
        let c_title = item.get("title").and_then(Value::as_str).unwrap_or("");
        let c_artist = item
            .get("artist")
            .and_then(|a| a.get("name"))
            .and_then(Value::as_str)
            .unwrap_or("");
        let c_album = item
            .get("album")
            .and_then(|a| a.get("title"))
            .and_then(Value::as_str)
            .unwrap_or("");
        let cover = item
            .get("album")
            .and_then(|a| a.get("cover_big").or_else(|| a.get("cover_medium")))
            .and_then(Value::as_str);
        let Some(cover) = cover.filter(|s| !s.is_empty()) else {
            continue;
        };
        if token_match(title, c_title)
            && ((!artist.is_empty() && token_match(artist, c_artist))
                || (!album.is_empty() && token_match(album, c_album)))
        {
            return Some(cover.to_string());
        }
    }
    None
}

fn upgrade_itunes_artwork(art: &str) -> String {
    if let Some(pos) = art.rfind('/') {
        let tail = &art[pos + 1..];
        if let Some(bb_idx) = tail.find("bb.") {
            let dims = &tail[..bb_idx];
            if let Some((w, h)) = dims.split_once('x') {
                if !w.is_empty()
                    && !h.is_empty()
                    && w.bytes().all(|b| b.is_ascii_digit())
                    && h.bytes().all(|b| b.is_ascii_digit())
                {
                    return format!("{}/600x600{}", &art[..pos], &tail[bb_idx..]);
                }
            }
        }
    }
    art.to_string()
}

fn search_itunes(artist: &str, title: &str, album: &str) -> Option<String> {
    let term = [artist, title]
        .into_iter()
        .filter(|s| !s.is_empty())
        .collect::<Vec<_>>()
        .join(" ");
    let url = format!(
        "https://itunes.apple.com/search?term={}&entity=song&limit=5",
        percent_encode_query(&term)
    );
    let raw = curl_fetch_bytes(&url, 6)?;
    let data: Value = serde_json::from_slice(&raw).ok()?;
    let norm_t = norm_text(title);
    for item in data.get("results")?.as_array()? {
        let c_title = item.get("trackName").and_then(Value::as_str).unwrap_or("");
        let c_artist = item.get("artistName").and_then(Value::as_str).unwrap_or("");
        let c_album = item
            .get("collectionName")
            .and_then(Value::as_str)
            .unwrap_or("");
        let art = item
            .get("artworkUrl100")
            .or_else(|| item.get("artworkUrl60"))
            .and_then(Value::as_str);
        let Some(art) = art.filter(|s| !s.is_empty()) else {
            continue;
        };
        let title_ok = token_match(title, c_title);
        let artist_ok = !artist.is_empty() && token_match(artist, c_artist);
        let album_ok = !album.is_empty() && token_match(album, c_album);
        let exact_long_title = norm_t == norm_text(c_title) && norm_t.chars().count() >= 6;
        if title_ok && (artist_ok || album_ok || exact_long_title) {
            return Some(upgrade_itunes_artwork(art));
        }
    }
    None
}

fn strip_topic_suffix(artist: &str) -> String {
    let trimmed = artist.trim();
    let lower = trimmed.to_lowercase();
    if let Some(pos) = lower.rfind("topic") {
        if pos + 5 == lower.len() {
            let before = trimmed[..pos].trim_end();
            if let Some(no_dash) = before.strip_suffix('-') {
                return no_dash.trim_end().to_string();
            }
        }
    }
    trimmed.to_string()
}

fn handle_lookup(title: &str, artist: &str, album: &str, target: &Path) -> i32 {
    if is_valid_image(target) {
        return 0;
    }
    let clean_artist = strip_topic_suffix(artist);
    let clean_title = title.trim();
    let clean_album = album.trim();
    if clean_title.is_empty() || (clean_artist.is_empty() && clean_album.is_empty()) {
        return 1;
    }
    let cover_url = search_deezer(&clean_artist, clean_title, clean_album)
        .or_else(|| search_itunes(&clean_artist, clean_title, clean_album));
    match cover_url {
        Some(url) if download_image(&url, target) => 0,
        _ => 1,
    }
}

fn main() {
    let mut url = String::new();
    let mut lookup = false;
    let mut title = String::new();
    let mut artist = String::new();
    let mut album = String::new();
    let mut target: Option<PathBuf> = None;

    let mut args = env::args().skip(1);
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--url" => url = args.next().unwrap_or_default(),
            "--lookup" => lookup = true,
            "--title" => title = args.next().unwrap_or_default(),
            "--artist" => artist = args.next().unwrap_or_default(),
            "--album" => album = args.next().unwrap_or_default(),
            "--target" => target = args.next().map(PathBuf::from),
            _ => {}
        }
    }

    let Some(target) = target else {
        eprintln!("dots-cover: --target is required");
        std::process::exit(2);
    };

    let code = if !url.is_empty() {
        handle_url(&url, &target)
    } else if lookup {
        handle_lookup(&title, &artist, &album, &target)
    } else {
        1
    };
    std::process::exit(code);
}
