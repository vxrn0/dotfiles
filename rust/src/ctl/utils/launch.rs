use std::env;
use std::path::Path;
use std::process::{Command, Stdio};

fn in_path(bin: &str) -> bool {
    if bin.contains('/') {
        return Path::new(bin).is_file();
    }
    let path_var = env::var_os("PATH").unwrap_or_default();
    env::split_paths(&path_var).any(|dir| dir.join(bin).is_file())
}

pub fn run_args(args: &[String]) -> i32 {
    for raw in args {
        let trimmed = raw.trim();
        if trimmed.is_empty() {
            continue;
        }
        if trimmed.contains("&&") || trimmed.contains("||") || trimmed.contains('|') {
            if Command::new("sh")
                .args(["-c", trimmed])
                .stdin(Stdio::null())
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .spawn()
                .is_ok()
            {
                return 0;
            }
            continue;
        }
        let mut parts = trimmed.split_whitespace();
        let Some(bin) = parts.next() else {
            continue;
        };
        if !in_path(bin) {
            continue;
        }
        let args: Vec<&str> = parts.collect();
        if Command::new(bin)
            .args(&args)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .is_ok()
        {
            return 0;
        }
    }
    0
}
