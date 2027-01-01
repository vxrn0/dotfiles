use std::process::{Command, Stdio};

/// Types `text` into the currently focused Wayland window via `wtype`.
/// Falls back to copying into the Wayland clipboard via `wl-copy` if `wtype` fails.
pub fn inject_text(text: &str) -> Result<bool, String> {
    if text.is_empty() {
        return Ok(false);
    }

    let wtype_ok = Command::new("wtype")
        .args(["--", text])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false);

    if wtype_ok {
        return Ok(false);
    }

    let copied = copy_clipboard(text)?;
    if copied {
        Ok(true)
    } else {
        Err("both wtype and wl-copy failed".to_string())
    }
}

fn copy_clipboard(text: &str) -> Result<bool, String> {
    let mut child = Command::new("wl-copy")
        .args(["--", text])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| format!("failed to run wl-copy: {e}"))?;
    let status = child
        .wait()
        .map_err(|e| format!("wl-copy wait failed: {e}"))?;
    Ok(status.success())
}

pub fn notify(summary: &str, body: &str, expire_ms: u32) {
    let mut cmd = Command::new("notify-send");
    cmd.args([
        "-a",
        "dots-dictate",
        "-h",
        "string:x-canonical-private-synchronous:dots-dictate",
        "-t",
        &expire_ms.to_string(),
        summary,
    ]);
    if !body.is_empty() {
        cmd.arg(body);
    }
    let _ = cmd
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
}
