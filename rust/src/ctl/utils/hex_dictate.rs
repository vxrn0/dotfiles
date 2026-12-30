use std::os::unix::process::CommandExt;
use std::process::{Command, Stdio};
use serde_json::Value;

pub fn run_args(_args: &[String]) -> i32 {
    inner_main();
    0
}

fn inner_main() {
    if let Ok(status_out) = Command::new("hex")
        .args(["status", "--json"])
        .stderr(Stdio::null())
        .output()
    {
        if status_out.status.success() {
            if let Ok(st) = serde_json::from_slice::<Value>(&status_out.stdout) {
                let capture = st
                    .get("capture")
                    .and_then(|c| c.get("state"))
                    .and_then(Value::as_str)
                    .unwrap_or("idle");
                if capture == "idle" {
                    let cur_lang = st
                        .get("model")
                        .and_then(|m| m.get("language"))
                        .and_then(Value::as_str)
                        .unwrap_or("");
                    if let Ok(dev_out) = Command::new("hyprctl")
                        .args(["devices", "-j"])
                        .stderr(Stdio::null())
                        .output()
                    {
                        if dev_out.status.success() {
                            if let Ok(devs) = serde_json::from_slice::<Value>(&dev_out.stdout) {
                                let keymap = devs
                                    .get("keyboards")
                                    .and_then(Value::as_array)
                                    .and_then(|arr| {
                                        arr.iter().find(|k| {
                                            k.get("main").and_then(Value::as_bool) == Some(true)
                                        })
                                    })
                                    .and_then(|k| k.get("active_keymap"))
                                    .and_then(Value::as_str)
                                    .unwrap_or("");
                                let lang = if keymap.contains("Russian") {
                                    Some("ru")
                                } else if keymap.contains("English") {
                                    Some("en")
                                } else {
                                    None
                                };
                                if let Some(l) = lang {
                                    if l != cur_lang {
                                        let _ = Command::new("hex")
                                            .args(["model", "use", "nemotron_3_5_asr", "--language", l])
                                            .stdout(Stdio::null())
                                            .stderr(Stdio::null())
                                            .status();
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    let _ = Command::new("hex").args(["dictation", "toggle"]).exec();
}
