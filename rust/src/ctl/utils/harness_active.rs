use std::collections::BTreeSet;
use std::fs;
use std::path::Path;

pub fn run_args(_args: &[String]) -> i32 {
    inner_main();
    0
}

fn inner_main() {
    let mut found = BTreeSet::new();
    let Ok(entries) = fs::read_dir("/proc") else {
        return;
    };
    for entry in entries.flatten() {
        let name = entry.file_name();
        if !name.to_string_lossy().bytes().all(|b| b.is_ascii_digit()) {
            continue;
        }
        let Ok(raw) = fs::read(entry.path().join("cmdline")) else {
            continue;
        };
        if raw.is_empty() {
            continue;
        }
        let args: Vec<&str> = raw
            .split(|&b| b == 0)
            .filter(|s| !s.is_empty())
            .filter_map(|s| std::str::from_utf8(s).ok())
            .collect();
        let Some(first) = args.first() else {
            continue;
        };
        let bin = Path::new(first)
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("");
        match bin {
            "codex" if !args.contains(&"app-server") => {
                found.insert("codex");
            }
            "claude" => {
                found.insert("claude");
            }
            "opencode" if !args.contains(&"serve") => {
                found.insert("opencode");
            }
            _ => {}
        }
    }
    for name in found {
        println!("{name}");
    }
}
