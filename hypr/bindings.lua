-- Keep only your personal keybinding overrides here. Add new bindings or
-- unbind defaults before replacing them.

-- See current bindings and descriptions:
--   omarchy menu keybindings --print

-- To disable every Omarchy default binding, set this in
-- ~/.config/hypr/hyprland.lua before require("default.hypr.omarchy"), then add
-- only the bindings you want below:
--   omarchy_default_bindings = false

-- To disable all preinstalled app/webapp bindings, set:
--   omarchy_preinstalled_bindings = false

-- Add a new binding.
-- o.bind("SUPER + SHIFT + R", "SSH", "alacritty -e ssh your-server")

-- Change an existing binding by unbinding it first, then binding the key again.
-- This example changes SUPER+SPACE from the launcher to the Omarchy root menu.
-- hl.unbind("SUPER + SPACE")
-- o.bind("SUPER + SPACE", "Omarchy menu", "omarchy-menu toggle root")

-- Disable a default binding without replacing it.
-- hl.unbind("SUPER + SHIFT + B")

-- Logitech MX Keys examples:
-- o.bind("SUPER + SHIFT + S", nil, "omarchy-capture-screenshot")
-- o.bind("SUPER + H", nil, "voxtype record toggle")
-- o.bind("SUPER + PERIOD", nil, "omarchy-shell shell toggle omarchy.emojis")

-- Rebind SUPER+BACKSPACE from Omarchy's generic opaque-prop toggle to a
-- 100%/80% alpha toggle for the focused window (see hyprland.lua for the
-- Alacritty default-opaque rule).
hl.unbind("SUPER + BACKSPACE")
o.bind("SUPER + BACKSPACE", "Toggle window opacity 80%", "window-opacity-toggle")

-- Dictation keys from before Alt + Space and Right Alt became the defaults.
-- Remove these lines to give the keys back to applications.
if o.dictation_installed and o.dictation_installed() then
  o.rebind("SUPER + CTRL + X", "Toggle dictation", "omarchy-dictation toggle")
  o.bind_hold("F9", "Start dictation (push-to-talk)", "omarchy-dictation start", "Stop dictation (push-to-talk)", "omarchy-dictation stop")
end

-- Super + L and the display key toggle tiling <-> floating only (no scrolling).
-- The bar's workspace click uses the same script (esteban.workspaces plugin).
o.rebind("SUPER + L", "Toggle tiling/floating", "omarchy-workspace-layout-tile-float")
o.rebind("SUPER + ALT + L", "Toggle tiling/floating", "omarchy-workspace-layout-tile-float")
o.rebind("XF86Display", "Toggle tiling/floating", "omarchy-workspace-layout-tile-float")
