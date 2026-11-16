-- Pull in the wezterm API
local wezterm = require("wezterm")

-- This will hold the configuration.
local config = wezterm.config_builder()

-- Setup color_scheme:
config.color_scheme = "tokyonight_night"

config.enable_tab_bar = false

config.audible_bell = "Disabled"

config.enable_csi_u_key_encoding = true

config.font = wezterm.font("JetBrainsMono Nerd Font")

config.keys = {
  { key = "Enter", mods = "SHIFT", action = wezterm.action.SendString("\x1b[13;2u") },
}

config.window_background_opacity = 1.0
config.text_background_opacity = 1.0

return config
