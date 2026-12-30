-- Default variables
-- Copy these to ~/.config/hypr/custom/variables.lua to make changes in a dotfiles-update-friendly manner

-- The folder within ~/.config/quickshell containing the config
hl.env("qsConfig", "dotfiles")

-- Apps
-- PULL REQUESTS ADDING MORE WILL NOT BE ACCEPTED, CONFIG FOR YOURSELF
terminal = "foot"
fileManager = "dots ctl launch 'nautilus' 'nemo' 'thunar' 'foot fish -c yazi'"
browser = "dots ctl launch 'google-chrome-stable' 'zen-browser' 'firefox' 'brave' 'chromium' 'microsoft-edge-stable' 'opera' 'librewolf'"
codeEditor = "~/.local/bin/monaco"
officeSoftware = "dots ctl launch 'wps' 'onlyoffice-desktopeditors' 'libreoffice'"
textEditor = "~/.local/bin/monaco"
volumeMixer = "dots ctl launch 'pavucontrol-qt' 'pavucontrol'"
taskManager = "dots ctl launch 'gnome-system-monitor' 'plasma-systemmonitor --page-name Processes' 'command -v btop && foot fish -c btop'"

workspaceGroupSize = 10
