use std::fs;
use std::process::{Command, Stdio};

use serde_json::Value;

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

    let tmp = std::env::temp_dir().join(format!("dots-snip-{}.png", std::process::id()));
    let grim_ok = Command::new("grim")
        .args(["-g", &geom])
        .arg(&tmp)
        .status()
        .map(|s| s.success())
        .unwrap_or(false);
    if !grim_ok {
        let _ = fs::remove_file(&tmp);
        std::process::exit(1);
    }

    let form_arg = format!("files[]=@{}", tmp.to_string_lossy());
    let upload = Command::new("curl")
        .args(["-sF", &form_arg, "https://uguu.se/upload"])
        .stderr(Stdio::null())
        .output();
    let _ = fs::remove_file(&tmp);

    let Ok(out) = upload else {
        std::process::exit(1);
    };
    let url = serde_json::from_slice::<Value>(&out.stdout)
        .ok()
        .and_then(|v| {
            v.get("files")?
                .as_array()?
                .first()?
                .get("url")?
                .as_str()
                .map(String::from)
        });
    if let Some(link) = url {
        let _ = Command::new("xdg-open")
            .arg(format!("https://lens.google.com/uploadbyurl?url={link}"))
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn();
    }
}
