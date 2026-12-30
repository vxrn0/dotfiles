use std::process::{Command, Stdio};

pub fn run_args(_args: &[String]) -> i32 {
    let data = Command::new("secret-tool")
        .args(["lookup", "application", "dotfiles"])
        .stderr(Stdio::null())
        .output()
        .ok()
        .map(|o| String::from_utf8_lossy(&o.stdout).trim_end_matches('\n').to_string())
        .unwrap_or_default();

    if data.is_empty() {
        if super::is_unlocked() == 0 {
            println!("not found");
            return 1;
        } else {
            println!("locked");
            return 2;
        }
    }

    println!("{data}");
    0
}
