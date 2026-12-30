use std::process::{Command, Stdio};
use serde_json::Value;

pub fn run_args(_args: &[String]) -> i32 {
    inner_main();
    0
}

fn inner_main() {
    let Ok(out) = Command::new("hyprctl")
        .args(["devices", "-j"])
        .stderr(Stdio::null())
        .output()
    else {
        println!();
        return;
    };
    if !out.status.success() {
        println!();
        return;
    }
    let caps = serde_json::from_slice::<Value>(&out.stdout)
        .ok()
        .and_then(|v| {
            v.get("keyboards")?
                .as_array()?
                .iter()
                .find(|k| k.get("main").and_then(Value::as_bool) == Some(true))?
                .get("capsLock")?
                .as_bool()
        })
        .unwrap_or(false);
    if caps {
        println!("Caps Lock active");
    } else {
        println!();
    }
}
