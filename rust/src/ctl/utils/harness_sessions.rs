use std::fs;
use std::path::Path;
use std::process::{Command, Stdio};

const HARNESSES: &[&str] = &["opencode", "codex", "claude", "gemini", "aider", "crush"];

pub fn run_args(_args: &[String]) -> i32 {
    inner_main();
    0
}

fn inner_main() {
    let Ok(out) = Command::new("ps")
        .args(["-eo", "pid=,etimes=,args="])
        .stderr(Stdio::null())
        .output()
    else {
        return;
    };
    if !out.status.success() {
        return;
    }
    let text = String::from_utf8_lossy(&out.stdout);
    for line in text.lines() {
        let mut parts = line.split_whitespace();
        let (Some(pid), Some(etimes), Some(cmd)) = (parts.next(), parts.next(), parts.next())
        else {
            continue;
        };
        let name = Path::new(cmd)
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("");
        if !HARNESSES.contains(&name) {
            continue;
        }
        let Ok(cwd) = fs::read_link(format!("/proc/{pid}/cwd")) else {
            continue;
        };
        println!("{name}\t{etimes}\t{}", cwd.to_string_lossy());
    }
}
