use std::fs;
use std::path::Path;

pub fn run_args(_args: &[String]) -> i32 {
    inner_main();
    0
}

fn inner_main() {
    let base = Path::new("/sys/class/power_supply");
    let Ok(entries) = fs::read_dir(base) else {
        println!();
        return;
    };

    let mut bat_dir = None;
    for entry in entries.flatten() {
        let name = entry.file_name();
        if name.to_string_lossy().contains("BAT") && entry.path().join("uevent").is_file() {
            bat_dir = Some(entry.path());
            break;
        }
    }

    let Some(dir) = bat_dir else {
        println!();
        return;
    };

    let status = fs::read_to_string(dir.join("status"))
        .unwrap_or_default()
        .trim()
        .to_string();
    let capacity = fs::read_to_string(dir.join("capacity"))
        .unwrap_or_default()
        .trim()
        .to_string();
    let charging = status == "Charging";

    if charging {
        println!("(+) {capacity}%");
    } else {
        println!("{capacity}% remaining");
    }
}
