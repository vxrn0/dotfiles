-- Minimal native Wayland Hyprland config for the greetd login screen.
-- Exits automatically once the Quickshell greeter exits after launching the user session.

hl.monitor({
    output = "",
    mode = "1920x1080@99.93Hz",
    position = "auto",
    scale = 1
})

hl.env("QT_QPA_PLATFORM", "wayland")
hl.env("XDG_CACHE_HOME", "/tmp/greeter-cache")
hl.env("XDG_STATE_HOME", "/tmp/greeter-state")
hl.env("HYPRCURSOR_THEME", "Bibata-Modern-Classic")
hl.env("HYPRCURSOR_SIZE", "24")
hl.env("XCURSOR_THEME", "Bibata-Modern-Classic")
hl.env("XCURSOR_SIZE", "24")

hl.config({
    general = {
        gaps_in = 0,
        gaps_out = 0,
        border_size = 0
    },
    decoration = {
        rounding = 0,
        blur = { enabled = false },
        shadow = { enabled = false }
    },
    animations = {
        enabled = false
    },
    input = {
        kb_layout = "us,ru",
        kb_options = "grp:alt_shift_toggle",
        numlock_by_default = true,
        repeat_delay = 250,
        repeat_rate = 35
    },
    misc = {
        disable_hyprland_logo = true,
        disable_splash_rendering = true,
        disable_autoreload = true,
        force_default_wallpaper = 0
    },
    xwayland = {
        enabled = false
    }
})

hl.on("hyprland.start", function()
    hl.exec_cmd("hyprctl setcursor Bibata-Modern-Classic 24")
    hl.exec_cmd("qs -p /etc/greetd/quickshell; hyprctl dispatch 'hl.dsp.exit()'")
end)
