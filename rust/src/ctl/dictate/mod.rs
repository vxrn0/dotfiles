mod audio;
mod daemon;
mod inject;
mod models;

use std::env;
use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixStream;
use std::process::{Command, Stdio};
use std::thread;
use std::time::{Duration, Instant};

fn send_command(cmd: &str) -> Result<String, std::io::Error> {
    let mut stream = UnixStream::connect(daemon::socket_path())?;
    stream.set_read_timeout(Some(Duration::from_secs(60)))?;
    writeln!(stream, "{cmd}")?;
    let mut reader = BufReader::new(stream);
    let mut reply = String::new();
    reader.read_line(&mut reply)?;
    Ok(reply.trim().to_string())
}

fn ensure_daemon() -> Result<(), String> {
    if UnixStream::connect(daemon::socket_path()).is_ok() {
        return Ok(());
    }
    let exe = env::current_exe().map_err(|e| format!("failed to resolve dots binary: {e}"))?;
    Command::new(exe)
        .args(["ctl", "dictate", "daemon"])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| format!("failed to start dictate daemon: {e}"))?;

    let deadline = Instant::now() + Duration::from_secs(20);
    while Instant::now() < deadline {
        if UnixStream::connect(daemon::socket_path()).is_ok() {
            return Ok(());
        }
        thread::sleep(Duration::from_millis(50));
    }
    Err("timed out waiting for dictate daemon".to_string())
}

fn decode_audio_file(path: &str) -> Result<Vec<f32>, String> {
    let out = Command::new("ffmpeg")
        .args([
            "-v",
            "error",
            "-i",
            path,
            "-f",
            "f32le",
            "-ac",
            "1",
            "-ar",
            "16000",
            "pipe:1",
        ])
        .stdin(Stdio::null())
        .stderr(Stdio::piped())
        .output()
        .map_err(|e| format!("failed to run ffmpeg: {e}"))?;
    if !out.status.success() {
        let err = String::from_utf8_lossy(&out.stderr);
        return Err(format!("ffmpeg failed: {}", err.trim()));
    }
    let mut pcm = Vec::with_capacity(out.stdout.len() / 4);
    for chunk in out.stdout.chunks_exact(4) {
        pcm.push(f32::from_le_bytes([chunk[0], chunk[1], chunk[2], chunk[3]]));
    }
    Ok(pcm)
}

fn parse_lang_arg(args: &[String]) -> (Option<String>, Vec<String>) {
    let mut lang = None;
    let mut rest = Vec::new();
    let mut i = 0;
    while i < args.len() {
        if args[i] == "--lang" {
            if let Some(v) = args.get(i + 1) {
                lang = Some(v.clone());
                i += 2;
                continue;
            }
        }
        rest.push(args[i].clone());
        i += 1;
    }
    (lang, rest)
}

pub fn run_args(args: &[String]) -> i32 {
    let (lang, rest) = parse_lang_arg(args);
    let sub = rest.first().map(String::as_str).unwrap_or("toggle");
    let wire_cmd = match &lang {
        Some(l) => format!("{sub} {l}"),
        None => sub.to_string(),
    };

    match sub {
        "toggle" | "start" => {
            if let Err(e) = ensure_daemon() {
                inject::notify("Dictation error", &e, 4000);
                eprintln!("dots-dictate: {e}");
                return 1;
            }
            match send_command(&wire_cmd) {
                Ok(reply) if !reply.starts_with("err ") => 0,
                Ok(reply) => {
                    eprintln!("dots-dictate: {reply}");
                    1
                }
                Err(e) => {
                    eprintln!("dots-dictate: {e}");
                    1
                }
            }
        }
        "stop" | "cancel" => match send_command(&wire_cmd) {
            Ok(reply) if !reply.starts_with("err ") => 0,
            Ok(reply) => {
                eprintln!("dots-dictate: {reply}");
                1
            }
            Err(_) => 0,
        },
        "quit" => match send_command("quit") {
            Ok(_) | Err(_) => 0,
        },
        "status" => match send_command("status") {
            Ok(reply) => {
                println!("{reply}");
                0
            }
            Err(_) => {
                println!("stopped");
                0
            }
        },
        "daemon" => match daemon::run_daemon() {
            Ok(()) => 0,
            Err(e) => {
                eprintln!("dots-dictate: {e}");
                1
            }
        },
        "install" => match models::ensure_models() {
            Ok(paths) => {
                println!("{}", paths.dir.display());
                0
            }
            Err(e) => {
                eprintln!("dots-dictate: {e}");
                1
            }
        },
        "transcribe" => {
            let Some(file) = rest.get(1) else {
                eprintln!("usage: dots ctl dictate transcribe [--lang en|ru] <audio-file>");
                return 2;
            };
            let res = (|| -> Result<String, String> {
                let paths = models::ensure_models()?;
                let (asr, lid) = daemon::load_models(&paths)?;
                let pcm = decode_audio_file(file)?;
                let (text, detected) =
                    daemon::transcribe_pcm(&asr, lid.as_ref(), &pcm, lang.as_deref(), "en")?;
                eprintln!("lang: {detected}");
                Ok(text)
            })();
            match res {
                Ok(text) => {
                    println!("{text}");
                    0
                }
                Err(e) => {
                    eprintln!("dots-dictate: {e}");
                    1
                }
            }
        }
        "-h" | "--help" | "help" => {
            eprintln!(
                "usage: dots ctl dictate {{toggle|start|stop|cancel|status|quit|daemon|install|transcribe <file>}} [--lang en|ru]"
            );
            0
        }
        other => {
            eprintln!("dots-dictate: unknown subcommand '{other}'");
            2
        }
    }
}
