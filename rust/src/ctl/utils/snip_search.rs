use std::fs;
use std::process::{Command, Stdio};

const LENS_UPLOAD_ENDPOINT: &str = "https://lens.google.com/v3/upload";
const LENS_USER_AGENT: &str =
    "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";

pub fn run_args(_args: &[String]) -> i32 {
    inner_main();
    0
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

    let tmp = std::env::temp_dir().join(format!("dots-snip-{}.jpg", std::process::id()));
    let grim_ok = Command::new("grim")
        .args(["-g", &geom, "-t", "jpeg", "-q", "88"])
        .arg(&tmp)
        .status()
        .map(|s| s.success())
        .unwrap_or(false);
    if !grim_ok {
        let _ = fs::remove_file(&tmp);
        std::process::exit(1);
    }

    let form_arg = format!("encoded_image=@{};type=image/jpeg", tmp.to_string_lossy());
    let upload = Command::new("curl")
        .args([
            "-sS",
            "--max-time",
            "15",
            "-o",
            "/dev/null",
            "-w",
            "%{redirect_url}",
            "-A",
            LENS_USER_AGENT,
            "-F",
            &form_arg,
            LENS_UPLOAD_ENDPOINT,
        ])
        .stderr(Stdio::null())
        .output();
    let _ = fs::remove_file(&tmp);

    let Ok(out) = upload else {
        std::process::exit(1);
    };
    let link = String::from_utf8_lossy(&out.stdout).trim().to_string();
    if link.starts_with("http://") || link.starts_with("https://") {
        let _ = Command::new("xdg-open")
            .arg(link)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn();
    } else {
        let _ = Command::new("notify-send")
            .args([
                "-u",
                "normal",
                "Google Lens",
                "Failed to upload screenshot",
                "-a",
                "Shell",
            ])
            .status();
    }
}
