use std::fs;
use std::process::{Command, Stdio};

const LENS_UPLOAD_ENDPOINT: &str = "https://lens.google.com/v3/upload";

pub fn run_args(_args: &[String]) -> i32 {
    inner_main();
    0
}

fn base64_encode(data: &[u8]) -> String {
    const TABLE: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(data.len().div_ceil(3) * 4);
    for chunk in data.chunks(3) {
        let b0 = chunk[0] as usize;
        let b1 = if chunk.len() > 1 { chunk[1] as usize } else { 0 };
        let b2 = if chunk.len() > 2 { chunk[2] as usize } else { 0 };
        out.push(TABLE[b0 >> 2] as char);
        out.push(TABLE[((b0 & 3) << 4) | (b1 >> 4)] as char);
        out.push(if chunk.len() > 1 {
            TABLE[((b1 & 15) << 2) | (b2 >> 6)] as char
        } else {
            '='
        });
        out.push(if chunk.len() > 2 {
            TABLE[b2 & 63] as char
        } else {
            '='
        });
    }
    out
}

fn inner_main() {
    let Ok(slurp) = Command::new("slurp").output() else {
        std::process::exit(1);
    };
    if !slurp.status.success() {
        return;
    }
    let geom = String::from_utf8_lossy(&slurp.stdout).trim().to_string();
    if geom.is_empty() {
        return;
    }

    let tmp_jpg = std::env::temp_dir().join(format!("dots-snip-{}.jpg", std::process::id()));
    let grim_ok = Command::new("grim")
        .args(["-g", &geom, "-t", "jpeg", "-q", "88"])
        .arg(&tmp_jpg)
        .status()
        .map(|s| s.success())
        .unwrap_or(false);
    if !grim_ok {
        let _ = fs::remove_file(&tmp_jpg);
        std::process::exit(1);
    }

    let bytes = match fs::read(&tmp_jpg) {
        Ok(b) => b,
        Err(_) => {
            let _ = fs::remove_file(&tmp_jpg);
            std::process::exit(1);
        }
    };
    let _ = fs::remove_file(&tmp_jpg);

    let b64 = base64_encode(&bytes);
    let html_path = std::env::temp_dir().join(format!("lens-{}.html", std::process::id()));
    // Submit directly from the user's browser so Google receives matching session cookies.
    let html = format!(
        "<!doctype html><meta charset=\"utf-8\"><title>Google Lens</title>\
<body style=\"font:14px system-ui;display:grid;place-items:center;height:100vh;margin:0\">\
Uploading to Google Lens...\
<form id=\"f\" method=\"POST\" enctype=\"multipart/form-data\" action=\"{LENS_UPLOAD_ENDPOINT}\" hidden>\
<input type=\"file\" name=\"encoded_image\" id=\"i\"></form>\
<script>const b=\"{b64}\";const s=atob(b),a=new Uint8Array(s.length);\
for(let k=0;k<s.length;k++)a[k]=s.charCodeAt(k);\
const d=new DataTransfer();d.items.add(new File([a],\"lens.jpg\",{{type:\"image/jpeg\"}}));\
document.getElementById(\"i\").files=d.files;document.getElementById(\"f\").submit();</script></body>"
    );

    if fs::write(&html_path, html).is_err() {
        std::process::exit(1);
    }

    let _ = Command::new("xdg-open")
        .arg(&html_path)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
    let _ = Command::new("bash")
        .args(["-c", r#"sleep 15; rm -f "$1""#, "_", &html_path.to_string_lossy()])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
}
