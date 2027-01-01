use std::env;
use std::fs::{self, File};
use std::io;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

use flate2::read::GzDecoder;

const TINYASR_COMMIT: &str = "c2e03f26442ab2e4b9e14c3919a85eede2f86d84";

struct ModelAsset {
    gz_name: &'static str,
    out_name: &'static str,
    sha256: &'static str,
}

const ASSETS: &[ModelAsset] = &[
    ModelAsset {
        gz_name: "en-ru-uk.tzf.gz",
        out_name: "en-ru-uk.tzf",
        sha256: "5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53",
    },
    ModelAsset {
        gz_name: "silero_vad.onnx.gz",
        out_name: "silero_vad.onnx",
        sha256: "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13",
    },
    ModelAsset {
        gz_name: "tinylid.bin.gz",
        out_name: "tinylid.bin",
        sha256: "3c5a84e8ef21c8245f07a9fe1f3ea2c0bf1366b2a2db7ecc26668d491ecf8e79",
    },
];

pub struct ModelPaths {
    pub dir: PathBuf,
    pub asr: PathBuf,
    pub vad: PathBuf,
    pub lid: PathBuf,
}

pub fn models_dir() -> PathBuf {
    if let Ok(dir) = env::var("DOTS_DICTATE_MODELS") {
        let trimmed = dir.trim();
        if !trimmed.is_empty() {
            return PathBuf::from(trimmed);
        }
    }
    let data_home = env::var("XDG_DATA_HOME")
        .ok()
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(env::var("HOME").unwrap_or_default()).join(".local/share"));
    data_home.join("dots/tinyasr")
}

pub fn model_paths() -> ModelPaths {
    let dir = models_dir();
    ModelPaths {
        asr: dir.join("en-ru-uk.tzf"),
        vad: dir.join("silero_vad.onnx"),
        lid: dir.join("tinylid.bin"),
        dir,
    }
}

fn verify_sha256(path: &Path, expected: &str) -> Result<(), String> {
    let out = Command::new("sha256sum")
        .arg(path)
        .stderr(Stdio::piped())
        .output()
        .map_err(|e| format!("failed to run sha256sum: {e}"))?;
    if !out.status.success() {
        return Err(format!("sha256sum failed for {}", path.display()));
    }
    let stdout = String::from_utf8_lossy(&out.stdout);
    let actual = stdout.split_whitespace().next().unwrap_or("");
    if actual != expected {
        return Err(format!(
            "checksum mismatch for {}: expected {expected}, got {actual}",
            path.display()
        ));
    }
    Ok(())
}

fn download_and_extract(dir: &Path, asset: &ModelAsset) -> Result<(), String> {
    let url = format!(
        "https://raw.githubusercontent.com/dkaraush/tinyasr/{TINYASR_COMMIT}/models/{}",
        asset.gz_name
    );
    let gz_path = dir.join(format!("{}.tmp", asset.gz_name));
    let out_path = dir.join(asset.out_name);
    let tmp_out = dir.join(format!("{}.tmp", asset.out_name));

    let status = Command::new("curl")
        .args(["-fsSL", "--retry", "2", "-o"])
        .arg(&gz_path)
        .arg(&url)
        .status()
        .map_err(|e| format!("failed to run curl: {e}"))?;
    if !status.success() {
        let _ = fs::remove_file(&gz_path);
        return Err(format!("failed to download {}", asset.gz_name));
    }

    if let Err(e) = verify_sha256(&gz_path, asset.sha256) {
        let _ = fs::remove_file(&gz_path);
        return Err(e);
    }

    let extract_res = (|| -> io::Result<()> {
        let gz_file = File::open(&gz_path)?;
        let mut decoder = GzDecoder::new(gz_file);
        let mut out_file = File::create(&tmp_out)?;
        io::copy(&mut decoder, &mut out_file)?;
        Ok(())
    })();
    let _ = fs::remove_file(&gz_path);

    if let Err(e) = extract_res {
        let _ = fs::remove_file(&tmp_out);
        return Err(format!("failed to decompress {}: {e}", asset.gz_name));
    }

    fs::rename(&tmp_out, &out_path).map_err(|e| {
        let _ = fs::remove_file(&tmp_out);
        format!("failed to install {}: {e}", out_path.display())
    })
}

pub fn ensure_models() -> Result<ModelPaths, String> {
    let paths = model_paths();
    fs::create_dir_all(&paths.dir)
        .map_err(|e| format!("failed to create {}: {e}", paths.dir.display()))?;

    for asset in ASSETS {
        let target = paths.dir.join(asset.out_name);
        if !target.is_file() {
            eprintln!("dots-dictate: downloading {}...", asset.gz_name);
            download_and_extract(&paths.dir, asset)?;
        }
    }

    Ok(paths)
}
