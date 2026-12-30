use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

const INDEX_THEME: &str = r#"[Icon Theme]
Name=Adwaita-Matugen
Comment=Adwaita with Matugen folder colors
Inherits=Adwaita
Example=folder

Directories=scalable/places,scalable/mimetypes

[scalable/places]
Context=Places
Size=128
MinSize=16
MaxSize=512
Type=Scalable

[scalable/mimetypes]
Context=MimeTypes
Size=128
MinSize=16
MaxSize=512
Type=Scalable
"#;

fn xdg_dir(var: &str, default_rel: &str) -> PathBuf {
    if let Ok(v) = env::var(var) {
        if !v.is_empty() {
            return PathBuf::from(v);
        }
    }
    let home = env::var("HOME").unwrap_or_default();
    PathBuf::from(home).join(default_rel)
}

fn is_hex(s: &str) -> bool {
    let bytes = s.as_bytes();
    bytes.len() == 7 && bytes[0] == b'#' && bytes[1..].iter().all(|b| b.is_ascii_hexdigit())
}

fn parse_rgb(hex: &str) -> (u16, u16, u16) {
    let r = u16::from_str_radix(&hex[1..3], 16).unwrap_or(0);
    let g = u16::from_str_radix(&hex[3..5], 16).unwrap_or(0);
    let b = u16::from_str_radix(&hex[5..7], 16).unwrap_or(0);
    (r, g, b)
}

fn blend_hex(a: &str, b: &str) -> String {
    let (r1, g1, b1) = parse_rgb(a);
    let (r2, g2, b2) = parse_rgb(b);
    format!("#{:02x}{:02x}{:02x}", (r1 + r2) / 2, (g1 + g2) / 2, (b1 + b2) / 2)
}

fn replace_ascii_case_insensitive(input: &str, needle: &str, replacement: &str) -> String {
    let lower = input.to_ascii_lowercase();
    let needle_lower = needle.to_ascii_lowercase();
    let mut out = String::with_capacity(input.len());
    let mut last = 0;
    for (idx, _) in lower.match_indices(&needle_lower) {
        out.push_str(&input[last..idx]);
        out.push_str(replacement);
        last = idx + needle_lower.len();
    }
    out.push_str(&input[last..]);
    out
}

fn recolor_svg(src: &Path, dst: &Path, replacements: &[(&str, &str)]) -> std::io::Result<()> {
    let mut content = fs::read_to_string(src)?;
    for &(from, to) in replacements {
        content = replace_ascii_case_insensitive(&content, from, to);
    }
    fs::write(dst, content)
}

pub fn run_args(_args: &[String]) -> i32 {
    inner_main();
    0
}

fn inner_main() {
    let state_home = xdg_dir("XDG_STATE_HOME", ".local/state");
    let data_home = xdg_dir("XDG_DATA_HOME", ".local/share");
    let colors_file = state_home.join("quickshell/user/generated/icons-colors.env");
    let src_dir = Path::new("/usr/share/icons/Adwaita/scalable");
    let dst_dir = data_home.join("icons/Adwaita-Matugen");

    if !colors_file.is_file() || !src_dir.join("places").is_dir() {
        return;
    }

    let Ok(raw) = fs::read_to_string(&colors_file) else {
        return;
    };

    let mut primary_front = String::new();
    let mut primary_highlight = String::new();
    let mut primary_tab = String::new();
    for line in raw.lines() {
        if let Some((k, v)) = line.split_once('=') {
            match k.trim() {
                "PRIMARY_FRONT" => primary_front = v.trim().to_string(),
                "PRIMARY_HIGHLIGHT" => primary_highlight = v.trim().to_string(),
                "PRIMARY_TAB" => primary_tab = v.trim().to_string(),
                _ => {}
            }
        }
    }

    if !is_hex(&primary_front) || !is_hex(&primary_highlight) || !is_hex(&primary_tab) {
        return;
    }

    let primary_fold = blend_hex(&primary_front, &primary_tab);
    let places_dst = dst_dir.join("scalable/places");
    let mimes_dst = dst_dir.join("scalable/mimetypes");
    if fs::create_dir_all(&places_dst).is_err() || fs::create_dir_all(&mimes_dst).is_err() {
        return;
    }
    let _ = fs::write(dst_dir.join("index.theme"), INDEX_THEME);

    let replacements: [(&str, &str); 5] = [
        ("#438de6", &primary_tab),
        ("#62a0ea", &primary_fold),
        ("#a4caee", &primary_front),
        ("#afd4ff", &primary_highlight),
        ("#c0d5ea", &primary_highlight),
    ];

    let exact_places = ["user-bookmarks.svg", "user-desktop.svg", "user-home.svg"];
    if let Ok(entries) = fs::read_dir(src_dir.join("places")) {
        for entry in entries.flatten() {
            let path = entry.path();
            if !path.is_file() {
                continue;
            }
            let Some(name) = path.file_name().and_then(|n| n.to_str()) else {
                continue;
            };
            if (name.starts_with("folder") && name.ends_with(".svg"))
                || exact_places.contains(&name)
            {
                let _ = recolor_svg(&path, &places_dst.join(name), &replacements);
            }
        }
    }

    let inode_src = src_dir.join("mimetypes/inode-directory.svg");
    if inode_src.is_file() {
        let _ = recolor_svg(
            &inode_src,
            &mimes_dst.join("inode-directory.svg"),
            &replacements,
        );
    }

    for cache_bin in ["gtk4-update-icon-cache", "gtk-update-icon-cache"] {
        if Command::new(cache_bin)
            .args(["-f", "-t"])
            .arg(&dst_dir)
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .is_ok()
        {
            break;
        }
    }

    if let Ok(out) = Command::new("gsettings")
        .args(["get", "org.gnome.desktop.interface", "icon-theme"])
        .stderr(Stdio::null())
        .output()
    {
        let current = String::from_utf8_lossy(&out.stdout)
            .trim()
            .trim_matches('\'')
            .to_string();
        if current == "Adwaita-Matugen" {
            let _ = Command::new("gsettings")
                .args(["set", "org.gnome.desktop.interface", "icon-theme", "Adwaita"])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
            let _ = Command::new("gsettings")
                .args([
                    "set",
                    "org.gnome.desktop.interface",
                    "icon-theme",
                    "Adwaita-Matugen",
                ])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
        } else if current == "Adwaita" || current.is_empty() {
            let _ = Command::new("gsettings")
                .args([
                    "set",
                    "org.gnome.desktop.interface",
                    "icon-theme",
                    "Adwaita-Matugen",
                ])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
        }
    }
}
