-- Pull in the wezterm API
local wezterm = require("wezterm")

-- This will hold the configuration.
local config = wezterm.config_builder()

-- Setup color_scheme:
config.color_scheme = "tokyonight_night"

config.enable_tab_bar = false

config.audible_bell = "Disabled"

-- Kitty keyboard protocol: lets apps distinguish Ctrl+Enter, Shift+Enter etc.
-- from a plain Enter, which a terminal otherwise cannot do. Replaces the
-- deprecated enable_csi_u_key_encoding; the two cannot both be enabled.
config.enable_kitty_keyboard = true

config.font = wezterm.font("JetBrainsMono Nerd Font")

config.keys = {
  { key = "Enter", mods = "SHIFT", action = wezterm.action.SendString("\x1b[13;2u") },
}

config.window_background_opacity = 1.0
config.text_background_opacity = 1.0

return config
