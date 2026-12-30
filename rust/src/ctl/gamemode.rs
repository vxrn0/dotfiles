use std::env;
use std::fs::{self, OpenOptions};
use std::os::unix::io::AsRawFd;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::thread;
use std::time::{Duration, Instant};

use serde_json::Value;

fn acquire_lock(path: &Path, timeout: Duration) -> Option<fs::File> {
    let file = OpenOptions::new()
        .create(true)
        .truncate(false)
        .write(true)
        .open(path)
        .ok()?;
    let fd = file.as_raw_fd();
    let deadline = Instant::now() + timeout;
    loop {
        let rc = unsafe { libc::flock(fd, libc::LOCK_EX | libc::LOCK_NB) };
        if rc == 0 {
            return Some(file);
        }
        if Instant::now() >= deadline {
            return None;
        }
        thread::sleep(Duration::from_millis(50));
    }
}

fn pgrep_exact(name: &str) -> bool {
    Command::new("pgrep")
        .args(["-x", name])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

fn kill_mpvpaper() {
    let _ = Command::new("pkill")
        .args(["-x", "mpvpaper"])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
    for _ in 0..30 {
        if !pgrep_exact("mpvpaper") {
            return;
        }
        thread::sleep(Duration::from_millis(100));
    }
    let _ = Command::new("pkill")
        .args(["-9", "-x", "mpvpaper"])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
}

fn sync_hex_layout() {
    let Ok(out) = Command::new("hyprctl")
        .args(["devices", "-j"])
        .stderr(Stdio::null())
        .output()
    else {
        return;
    };
    if !out.status.success() {
        return;
    }
    let Ok(data) = serde_json::from_slice::<Value>(&out.stdout) else {
        return;
    };
    let Some(keyboards) = data.get("keyboards").and_then(Value::as_array) else {
        return;
    };
    let keymap = keyboards
        .iter()
        .find(|k| k.get("main").and_then(Value::as_bool) == Some(true))
        .and_then(|k| k.get("active_keymap"))
        .and_then(Value::as_str)
        .unwrap_or("");
    let lang = if keymap.contains("Russian") {
        "ru"
    } else if keymap.contains("English") {
        "en"
    } else {
        return;
    };
    let _ = Command::new("hex")
        .args(["model", "use", "nemotron_3_5_asr", "--language", lang])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
}

fn enable_gamemode(state_file: &Path) {
    if !state_file.is_file() {
        let hex_active = Command::new("systemctl")
            .args(["--user", "is-active", "--quiet", "hex.service"])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .map(|s| s.success())
            .unwrap_or(false);
        let mpvpaper_active = pgrep_exact("mpvpaper");
        let content = format!(
            "hex_active={}\nmpvpaper_active={}\n",
            u8::from(hex_active),
            u8::from(mpvpaper_active)
        );
        let _ = fs::write(state_file, content);
    }

    let _ = Command::new("systemctl")
        .args(["--user", "stop", "hex.service"])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
    kill_mpvpaper();
}

fn disable_gamemode(state_file: &Path) {
    let mut hex_active = false;
    let mut mpvpaper_active = false;
    if let Ok(raw) = fs::read_to_string(state_file) {
        for line in raw.lines() {
            if let Some((k, v)) = line.split_once('=') {
                match k.trim() {
                    "hex_active" => hex_active = v.trim() == "1",
                    "mpvpaper_active" => mpvpaper_active = v.trim() == "1",
                    _ => {}
                }
            }
        }
        let _ = fs::remove_file(state_file);
    }

    if hex_active {
        let _ = Command::new("systemctl")
            .args(["--user", "start", "hex.service"])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
        sync_hex_layout();
    }

    let config_home = env::var("XDG_CONFIG_HOME")
        .ok()
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(env::var("HOME").unwrap_or_default()).join(".config"));
    let restore_script = config_home.join("hypr/custom/scripts/__restore_video_wallpaper.sh");

    if mpvpaper_active && restore_script.is_file() && !pgrep_exact("mpvpaper") {
        let _ = Command::new(&restore_script)
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn();
    }
}

pub fn run_args(args: &[String]) -> i32 {
    let mode = args.first().map(String::as_str).unwrap_or("");
    inner_main(mode);
    0
}

fn inner_main(mode: &str) {
    if mode != "on" && mode != "off" {
        eprintln!("usage: dots-gamemode {{on|off}}");
        std::process::exit(2);
    }

    let runtime_dir = env::var("XDG_RUNTIME_DIR")
        .ok()
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "/tmp".to_string());
    let state_dir = PathBuf::from(runtime_dir).join("dotfiles-gamemode");
    if fs::create_dir_all(&state_dir).is_err() {
        std::process::exit(1);
    }
    let lock_file = state_dir.join("lock");
    let state_file = state_dir.join("state");

    let Some(_guard) = acquire_lock(&lock_file, Duration::from_secs(15)) else {
        std::process::exit(1);
    };

    if mode == "on" {
        enable_gamemode(&state_file);
    } else {
        disable_gamemode(&state_file);
    }
}
