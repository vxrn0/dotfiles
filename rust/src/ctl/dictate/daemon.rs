use std::env;
use std::fs;
use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::thread;
use std::time::{Duration, Instant};

use serde_json::Value;

use crate::ctl::dictate::audio::Recorder;
use crate::ctl::dictate::inject::{inject_text, notify};
use crate::ctl::dictate::models::{self, ModelPaths};

const DEFAULT_IDLE_SECS: u64 = 1800;

pub fn socket_path() -> PathBuf {
    let runtime_dir = env::var("XDG_RUNTIME_DIR")
        .ok()
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "/tmp".to_string());
    PathBuf::from(runtime_dir).join("dots-dictate.sock")
}

fn idle_timeout() -> Option<Duration> {
    let secs = env::var("DOTS_DICTATE_IDLE_EXIT")
        .ok()
        .and_then(|s| s.parse::<u64>().ok())
        .unwrap_or(DEFAULT_IDLE_SECS);
    (secs > 0).then(|| Duration::from_secs(secs))
}

fn worker_threads() -> usize {
    env::var("DOTS_DICTATE_THREADS")
        .ok()
        .and_then(|s| s.parse::<usize>().ok())
        .filter(|&n| n >= 1)
        .unwrap_or_else(|| {
            thread::available_parallelism()
                .map(|n| n.get())
                .unwrap_or(4)
                .min(4)
        })
}

fn keyboard_layout_lang() -> &'static str {
    let Ok(out) = Command::new("hyprctl")
        .args(["devices", "-j"])
        .stderr(Stdio::null())
        .output()
    else {
        return "en";
    };
    if !out.status.success() {
        return "en";
    }
    let Ok(devs) = serde_json::from_slice::<Value>(&out.stdout) else {
        return "en";
    };
    let keymap = devs
        .get("keyboards")
        .and_then(Value::as_array)
        .and_then(|arr| {
            arr.iter()
                .find(|k| k.get("main").and_then(Value::as_bool) == Some(true))
        })
        .and_then(|k| k.get("active_keymap"))
        .and_then(Value::as_str)
        .unwrap_or("");
    if keymap.contains("Russian") {
        "ru"
    } else {
        "en"
    }
}

fn choose_lang(
    explicit_lang: Option<&str>,
    lid: Option<&tinyasr::lid::Model>,
    pcm: &[f32],
    fallback_lang: &str,
) -> String {
    if let Some(l) = explicit_lang.map(str::trim).filter(|s| !s.is_empty()) {
        return l.to_string();
    }
    if let Ok(env_lang) = env::var("DOTS_DICTATE_LANG") {
        let trimmed = env_lang.trim();
        if !trimmed.is_empty() {
            return trimmed.to_string();
        }
    }
    if let Some(lid) = lid {
        if let Some((lang, prob)) = lid.detect(pcm, &["en", "ru"]) {
            if prob >= 0.45 {
                return lang;
            }
        }
    }
    fallback_lang.to_string()
}

pub fn format_words(words: &[tinyasr::Word]) -> String {
    let mut out = String::new();
    for w in words {
        if w.text.is_empty() {
            continue;
        }
        if !out.is_empty() && !w.join {
            out.push(' ');
        }
        out.push_str(&w.text);
    }
    out.trim().to_string()
}

pub fn load_models(paths: &ModelPaths) -> Result<(tinyasr::Models, Option<tinyasr::lid::Model>), String> {
    let mut asr = tinyasr::Models::load_file(&paths.asr, &paths.vad)
        .map_err(|e| format!("failed to load TinyASR model: {e}"))?;
    asr.set_threads(worker_threads());

    let lid = if paths.lid.is_file() {
        match tinyasr::lid::Model::from_file(&paths.lid) {
            Ok(mut m) => {
                if let Ok(vad_bytes) = fs::read(&paths.vad) {
                    let _ = m.set_vad(&vad_bytes);
                }
                m.set_threads(worker_threads());
                Some(m)
            }
            Err(e) => {
                eprintln!("dots-dictate: tinylid unavailable ({e}), using keyboard layout");
                None
            }
        }
    } else {
        None
    };

    Ok((asr, lid))
}

pub fn transcribe_pcm(
    asr: &tinyasr::Models,
    lid: Option<&tinyasr::lid::Model>,
    pcm: &[f32],
    explicit_lang: Option<&str>,
    fallback_lang: &str,
) -> Result<(String, String), String> {
    if pcm.len() < (tinyasr::SAMPLE_RATE as usize / 10) {
        return Ok((String::new(), fallback_lang.to_string()));
    }
    let lang = choose_lang(explicit_lang, lid, pcm, fallback_lang);
    let mut tr = tinyasr::Transcription::new(asr, &lang, tinyasr::DEFAULT_BEAM)?;
    tr.push(pcm);
    tr.finish();
    let mut words = Vec::new();
    for piece in tr {
        words.extend(piece);
    }
    Ok((format_words(&words), lang))
}

struct DaemonState {
    asr: tinyasr::Models,
    lid: Option<tinyasr::lid::Model>,
    recorder: Option<(Recorder, String)>,
    last_activity: Instant,
}

impl DaemonState {
    fn status(&self) -> &'static str {
        if self.recorder.is_some() {
            "recording"
        } else {
            "idle"
        }
    }

    fn start_recording(&mut self) -> Result<&'static str, String> {
        if self.recorder.is_some() {
            return Ok("already recording");
        }
        let fallback_lang = keyboard_layout_lang().to_string();
        let rec = Recorder::start()?;
        self.recorder = Some((rec, fallback_lang));
        self.last_activity = Instant::now();
        notify("Dictation", "Listening…", 60000);
        Ok("recording")
    }

    fn finish_recording(&mut self, explicit_lang: Option<&str>) -> Result<String, String> {
        let Some((rec, fallback_lang)) = self.recorder.take() else {
            return Ok("idle".to_string());
        };
        let pcm = rec.stop();
        self.last_activity = Instant::now();
        if pcm.is_empty() {
            notify("Dictation", "No audio captured", 1500);
            return Ok("empty".to_string());
        }
        notify("Dictation", "Transcribing…", 10000);
        let (text, lang) = transcribe_pcm(&self.asr, self.lid.as_ref(), &pcm, explicit_lang, &fallback_lang)?;
        if text.is_empty() {
            notify("Dictation", "No speech detected", 1500);
            return Ok("empty".to_string());
        }
        match inject_text(&text) {
            Ok(true) => notify(&format!("Dictation ({lang})"), "Copied to clipboard", 2000),
            Ok(false) => notify(&format!("Dictation ({lang})"), &text, 1800),
            Err(e) => {
                notify("Dictation error", &e, 3000);
                return Err(e);
            }
        }
        self.last_activity = Instant::now();
        Ok(text)
    }

    fn cancel_recording(&mut self) -> &'static str {
        if let Some((rec, _)) = self.recorder.take() {
            rec.cancel();
            self.last_activity = Instant::now();
            notify("Dictation", "Cancelled", 1200);
            "cancelled"
        } else {
            "idle"
        }
    }
}

fn handle_client(stream: UnixStream, state: &mut DaemonState) -> bool {
    let mut reader = BufReader::new(match stream.try_clone() {
        Ok(s) => s,
        Err(_) => return false,
    });
    let mut line = String::new();
    if reader.read_line(&mut line).is_err() {
        return false;
    }
    let mut parts = line.trim().splitn(2, ' ');
    let cmd = parts.next().unwrap_or("");
    let arg = parts.next().map(str::trim).filter(|s| !s.is_empty());

    let (reply, should_quit) = match cmd {
        "toggle" => {
            if state.recorder.is_some() {
                match state.finish_recording(arg) {
                    Ok(_) => ("ok".to_string(), false),
                    Err(e) => (format!("err {e}"), false),
                }
            } else {
                match state.start_recording() {
                    Ok(msg) => (format!("ok {msg}"), false),
                    Err(e) => {
                        notify("Dictation error", &e, 3000);
                        (format!("err {e}"), false)
                    }
                }
            }
        }
        "start" => match state.start_recording() {
            Ok(msg) => (format!("ok {msg}"), false),
            Err(e) => {
                notify("Dictation error", &e, 3000);
                (format!("err {e}"), false)
            }
        },
        "stop" => match state.finish_recording(arg) {
            Ok(_) => ("ok".to_string(), false),
            Err(e) => (format!("err {e}"), false),
        },
        "cancel" => (format!("ok {}", state.cancel_recording()), false),
        "status" => (state.status().to_string(), false),
        "quit" => {
            let _ = state.cancel_recording();
            ("ok bye".to_string(), true)
        }
        _ => (format!("err unknown command: {cmd}"), false),
    };

    let mut writer = stream;
    let _ = writeln!(writer, "{reply}");
    should_quit
}

pub fn run_daemon() -> Result<(), String> {
    let sock = socket_path();
    if UnixStream::connect(&sock).is_ok() {
        return Ok(());
    }
    let _ = fs::remove_file(&sock);

    let paths = models::ensure_models()?;
    let (asr, lid) = load_models(&paths)?;

    let listener = UnixListener::bind(&sock)
        .map_err(|e| format!("failed to bind {}: {e}", sock.display()))?;
    listener
        .set_nonblocking(true)
        .map_err(|e| format!("failed to set nonblocking socket: {e}"))?;

    let mut state = DaemonState {
        asr,
        lid,
        recorder: None,
        last_activity: Instant::now(),
    };
    let idle = idle_timeout();

    loop {
        match listener.accept() {
            Ok((stream, _)) => {
                let _ = stream.set_nonblocking(false);
                if handle_client(stream, &mut state) {
                    break;
                }
            }
            Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                if let Some(limit) = idle {
                    if state.recorder.is_none() && state.last_activity.elapsed() >= limit {
                        break;
                    }
                }
                thread::sleep(Duration::from_millis(50));
            }
            Err(_) => {
                thread::sleep(Duration::from_millis(100));
            }
        }
    }

    let _ = fs::remove_file(&sock);
    Ok(())
}
