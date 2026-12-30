use std::process::{Command, Stdio};

fn main() {
    let data = Command::new("secret-tool")
        .args(["lookup", "application", "dotfiles"])
        .stderr(Stdio::null())
        .output()
        .ok()
        .map(|o| String::from_utf8_lossy(&o.stdout).trim_end_matches('\n').to_string())
        .unwrap_or_default();

    if data.is_empty() {
        if dots_keyring::is_unlocked() == 0 {
            println!("not found");
            std::process::exit(1);
        } else {
            println!("locked");
            std::process::exit(2);
        }
    }

    println!("{data}");
}
