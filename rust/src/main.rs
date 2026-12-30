use std::env;
use std::process;

fn print_help() {
    eprintln!(
        "\
usage: dots <group> <command> [args...]

groups:
  theme
    switch [args...]         Switch wallpaper and regenerate theme colors
    colors [args...]         Generate Material You palette or scheme-for-image
    apply-term               Push OSC color sequences to live terminals
    apply-code [args...]     Sync primaryColor into editor settings.json files
    recolor                  Recolor Adwaita-Matugen icon theme

  media
    thumbnails [args...]     Generate freedesktop wallpaper thumbnails
    regions [args...]        Detect UI regions in a screenshot
    record [args...]         Start/stop screen recording with wf-recorder
    recognize [args...]      Recognize playing music with songrec
    cover [args...]          Fetch and cache MPRIS cover art

  ctl
    hyprconfig [args...]     Edit hl.config({{...}}) overrides in Lua
    gamemode {{on|off}}        Toggle GPU/VRAM game mode
    keyring status           Check if login keyring is unlocked
    keyring unlock           Unlock login keyring
    keyring lookup           Look up dotfiles secret in keyring
    clip-prune               Prune old cliphist entries
    launch [cmds...]         Launch the first available command
    snip-search              Screenshot a region and open visual search
    lock-status              Print battery status for hyprlock
    lock-capslock            Print Caps Lock state for hyprlock
    hex-dictate              Sync language and toggle Hex dictation
    harness-active           List active AI CLI harnesses
    harness-sessions         List active AI CLI sessions

  monaco [serve | FILE]      Launch local Monaco editor or run server"
    );
}

fn dispatch(args: &[String]) -> i32 {
    if args.is_empty() || matches!(args[0].as_str(), "-h" | "--help" | "help") {
        print_help();
        return if args.is_empty() { 2 } else { 0 };
    }

    match args[0].as_str() {
        "theme" => match args.get(1).map(String::as_str) {
            Some("switch") => dots::theme::switch::run_args(&args[2..]),
            Some("colors") => dots::theme::colors::run_args(&args[2..]),
            Some("apply-term") => dots::theme::applycolor::run_args(&args[2..]),
            Some("apply-code") => dots::theme::material_code::run_args(&args[2..]),
            Some("recolor") => dots::theme::recolor::run_args(&args[2..]),
            _ => {
                eprintln!("dots: unknown theme subcommand");
                print_help();
                2
            }
        },
        "media" => match args.get(1).map(String::as_str) {
            Some("thumbnails") => dots::media::thumbnails::run_args(&args[2..]),
            Some("regions") => dots::media::regions::run_args(&args[2..]),
            Some("record") => dots::media::record::run_args(&args[2..]),
            Some("recognize") => dots::media::recognize::run_args(&args[2..]),
            Some("cover") => dots::media::cover::run_args(&args[2..]),
            _ => {
                eprintln!("dots: unknown media subcommand");
                print_help();
                2
            }
        },
        "ctl" => match args.get(1).map(String::as_str) {
            Some("hyprconfig") => dots::ctl::hyprconfig::run_args(&args[2..]),
            Some("gamemode") => dots::ctl::gamemode::run_args(&args[2..]),
            Some("keyring") => match args.get(2).map(String::as_str) {
                Some("status") | Some("is-unlocked") => dots::ctl::keyring::is_unlocked(),
                Some("unlock") => dots::ctl::keyring::unlock(),
                Some("lookup") | Some("try-lookup") => dots::ctl::keyring::try_lookup::run_args(&args[3..]),
                _ => {
                    eprintln!("dots: usage: dots ctl keyring {{status|unlock|lookup}}");
                    2
                }
            },
            Some("clip-prune") => dots::ctl::prune::run_args(&args[2..]),
            Some("launch") => dots::ctl::utils::launch::run_args(&args[2..]),
            Some("snip-search") => dots::ctl::utils::snip_search::run_args(&args[2..]),
            Some("lock-status") => dots::ctl::utils::hyprlock_status::run_args(&args[2..]),
            Some("lock-capslock") => dots::ctl::utils::hyprlock_capslock::run_args(&args[2..]),
            Some("hex-dictate") => dots::ctl::utils::hex_dictate::run_args(&args[2..]),
            Some("harness-active") => dots::ctl::utils::harness_active::run_args(&args[2..]),
            Some("harness-sessions") => dots::ctl::utils::harness_sessions::run_args(&args[2..]),
            _ => {
                eprintln!("dots: unknown ctl subcommand");
                print_help();
                2
            }
        },
        "monaco" => dots::monaco::run_args(&args[1..]),
        other => {
            eprintln!("dots: unknown group '{other}'");
            print_help();
            2
        }
    }
}

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    process::exit(dispatch(&args));
}
