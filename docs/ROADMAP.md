# Roadmap

Decisions, not ideas. Zones are in `AGENTS.md`.

## Done

| what | note |
|------|------|
| Hex as the dictation app | `hex-bin` from AUR, `hex.service` enabled, `Alt + Space` (`hex dictation toggle`). |
| Nemotron 3.5 ASR for Hex | Streaming ru/en model on GPU (`RTX 2070 SUPER`); `hex-sync-layout.sh` syncs layout language. |
| Snowhush | Installed, launched in `execs.lua`, configured in `.config/snowhush/settings`. |
| `hypruse` MCP for Hyprland | Computer-use MCP via `uvx hypruse` (`~/.gemini/config/mcp_config.json`, `HYPRUSE_CLIPBOARD=1`). |
| Zen from the AUR | `zen-browser-bin` installed, profile in `~/.zen`, flatpak removed. |
| Rust backend | All crates in `extras/rust/` built to `~/.local/bin/` and wired through wrapper scripts. |
| Terminal: `foot` | Replaces kitty (no Python venv needed); `extras/foot/build.sh` carries the close-animation patch. |
| CLI configs | `btop`, `yazi`, `lazygit`, and `fastfetch` with matugen templates for `btop` and `yazi`. |

## Decided against

| what | why |
|------|-----|
| Rune for the shell | `set_exclusive_zone(0)` is hardcoded, so the bar cannot reserve space. |
| Amane | Author paused it until mid-December. |
| Cloud dictation (Groq) | Local model chosen. |
| Pleamar | Closed — unnecessary rewrite, 14 panels would raise memory without lazy loading. |
| Seasonal desktop | Closed — dropped. |
