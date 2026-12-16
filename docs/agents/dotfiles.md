# dotfiles

Personal XDG config for a Hyprland + Quickshell desktop on Arch. The shell is called `dotfiles`.
Plain files. Derived from dots-hyprland; see `README.md` for credit and license.

`docs/ROADMAP.md` holds what is decided and what is still open.

Install: `git clone <repo> ~/dotfiles && ~/dotfiles/extras/install.sh`
(`--check` = preflight only, `--dry-run` = plan; `extras/verify.sh` checks the result).

## Zones

Three agents work here. Stay inside your zone.

- `main` — packages (`extras/`), Hyprland (`.config/hypr`), README, AGENTS, CI, install and verify.
- `quickshell` — the shell only: `.config/quickshell/dotfiles`. The largest area by far.
- `chore` — small cross-cutting fixes while the other two are busy: README cosmetics, CI, package
  list cleanups.

Every commit has the same author, so put the zone in the subject (`hypr:`, `bar:`,
`packages:`, `docs:`). That is the only way to tell the three apart in `git log`.

## Layout

- `.config/` — the XDG config tree, mirrors `~/.config`.
- `extras/` — everything else a fresh install needs: `install.sh`, package lists, vendored
  fonts, the SDDM theme, `mango/`.
- `.config/hypr/hyprland/*.lua` — Hyprland config (Lua, not hyprlang). Tweaks go here, not into
  the header-only `custom/*.lua` hooks.
- `.config/quickshell/dotfiles/` — the shell. Upstream code; changes stay small and hand-merged.
- `.config/matugen/` — wallpaper color pipeline. Its outputs are not authored by hand.
- `extras/mango/` — MangoWM port, parked and not installed; see its README before touching it.
- `scripts/check.sh` — local CI: shell syntax, tracked secrets, README preview, `install.sh --help`.
  `tests/test_config.sh` is what it runs.

## Conventions

- Everything is written in English. Commits are authored as `vxrn <vxrn@tutamail.com>`.
- Never stage secrets or machine state: browser profiles, credentials, `fish_variables`, caches.
- Generated, do not hand-edit: `hyprland/colors.lua`, `hyprlock/colors.conf`, `foot/colors.ini`,
  `gtk-3.0/gtk.css`, `gtk-4.0/gtk.css`. They are committed only as first-boot seeds.
- Terminal is foot, file manager is Nautilus, editor is `~/.local/bin/monaco`, launcher and power
  menu come from the shell. `foot/foot.ini` carries an `@HOME@` placeholder because foot requires an
  absolute `include` path; `extras/install.sh` substitutes it.
- No zsh, kitty, konsole, fuzzel, wlogout, mpv, dolphin or Kvantum. Do not reintroduce them as
  fallbacks.
- The name `dotfiles` must stay in sync in `hl.env("qsConfig")`, `QUICKSHELL_CONFIG_NAME` in the
  color scripts, and the fish alias `q`.

## Extras that need a manual step

- `monaco-editor` comes from `extras/install.sh`; the editor also needs `npm install -g monaco-editor`.
- `hex` (`hex-bin` from AUR) needs `systemctl --user enable --now hex.service` and the
  `nemotron_3_5_asr` model; `hyprland/scripts/hex-sync-layout.sh` syncs its language with the
  active Hyprland keyboard layout.
- `snowhush` is started from `hyprland/execs.lua` with config in `.config/snowhush/settings`.
- `hypruse` (Hyprland computer-use MCP) runs via `uvx hypruse` (`~/.gemini/config/mcp_config.json`,
  with `HYPRUSE_CLIPBOARD=1`), using `grim`, `wtype`, and `wl-clipboard`.
- `hyprland/scripts/build-dynamic-cursors.sh` rebuilds the cursor plugin.
  `hyprland/scripts/ensure-dynamic-cursors.sh` loads it at login and rebuilds it first when
  Hyprland was updated, because the ABI check rejects the old build.
- `extras/foot/build.sh` builds foot with the local close-animation patch and installs it to
  `~/.local/bin/foot`. Re-run it after every foot update. The patch is local because foot forbids
  AI-assisted contributions.

## Verify

```sh
for f in .config/hypr/hyprland/*.lua .config/hypr/custom/*.lua; do luac -p "$f"; done
bash -n .config/quickshell/dotfiles/scripts/colors/switchwall.sh
python3 -c "import tomllib;tomllib.load(open('.config/matugen/config.toml','rb'))"
./extras/install.sh --check
git grep -lP '[\x{0400}-\x{04FF}]' -- ':!*.ttf' ':!*.png' ':!*.jpg'
```
