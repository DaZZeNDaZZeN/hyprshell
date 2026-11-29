---------------------
---- KEYBINDINGS ----
---------------------

kb_layout_change_keybind = "grp:win_space_toggle"
local ipc = "qs -c hyprshell ipc call shell "

-- Load user keybinding overrides configured in Hyprshell Settings -> Keybindings
package.loaded["hyprshell_keybinds"] = nil
local ok_kb, kb_overrides = pcall(require, "hyprshell_keybinds")
local kb = (ok_kb and type(kb_overrides) == "table") and kb_overrides or {}
local fast_scroll_binds = (kb.__fast_scroll ~= false)

local function is_wheel_spec(keys)
	local k = keys:lower()
	return k:find("mouse_up", 1, true) ~= nil
		or k:find("mouse_down", 1, true) ~= nil
		or k:find("mouse_left", 1, true) ~= nil
		or k:find("mouse_right", 1, true) ~= nil
end

local function bind_key(id, default_keys, dispatcher, opts)
	local keys = kb[id]
	if keys == nil then
		keys = default_keys
	end
	if type(keys) == "string" and keys ~= "" then
		local effective_opts = opts
		if is_wheel_spec(keys) then
			-- Hyprland wheel axis events never emit a release event, so repeating=true (binde)
			-- starts an endless key-repeat timer after a single scroll notch. Strip repeating on wheel binds.
			if opts and opts.repeating then
				effective_opts = {}
				for k, v in pairs(opts) do
					if k ~= "repeating" then
						effective_opts[k] = v
					end
				end
				if next(effective_opts) == nil then
					effective_opts = nil
				end
			end
		end
		return hl.bind(keys, dispatcher, effective_opts)
	end
end

-- Temporary empty submap used by Settings -> Keybindings while recording a shortcut
hl.define_submap("__hyprshell_capture", function()
	hl.bind("CONTROL + ALT + ESCAPE", hl.dsp.submap("reset"))
end)

-- Session & Windows
local closeWindowBind = bind_key("close_window", mainMod .. " + C", hl.dsp.window.close())
bind_key(
	"exit_hyprland",
	mainMod .. " + M",
	hl.dsp.exec_cmd("command -v hyprshutdown >/dev/null 2>&1 && hyprshutdown || hyprctl dispatch 'hl.dsp.exit()'")
)

-- Applications
bind_key("terminal", mainMod .. " + T", hl.dsp.exec_cmd(terminal))
bind_key("terminal_alt", "CONTROL + ALT + T", hl.dsp.exec_cmd(terminal))
bind_key("file_manager", mainMod .. " + E", hl.dsp.exec_cmd(fileManager))
bind_key("browser", mainMod .. " + W", hl.dsp.exec_cmd(browser or "firefox"))

-- Window state
bind_key("toggle_float", mainMod .. " + B", hl.dsp.window.float({ action = "toggle" }))
bind_key("fullscreen", mainMod .. " + F", hl.dsp.window.fullscreen({ mode = "fullscreen" }))
bind_key("maximize", mainMod .. " + G", hl.dsp.window.fullscreen({ mode = "maximized" }))
bind_key("pseudo", mainMod .. " + P", hl.dsp.window.pseudo())
bind_key("toggle_split", mainMod .. " + J", hl.dsp.layout("togglesplit")) -- dwindle only

-- Shell Panels & Utilities
bind_key("launcher", mainMod .. " + R", hl.dsp.exec_cmd(ipc .. "toggle launcher"))
bind_key("notifications", mainMod .. " + N", hl.dsp.exec_cmd(ipc .. "toggle notifications"))
bind_key("control_center", mainMod .. " + H", hl.dsp.exec_cmd(ipc .. "toggle controlcenter"))
bind_key("cc_wifi", "", hl.dsp.exec_cmd(ipc .. "togglePage controlcenter wifi"))
bind_key("cc_bluetooth", "", hl.dsp.exec_cmd(ipc .. "togglePage controlcenter bt"))
bind_key("cc_mixer", "", hl.dsp.exec_cmd(ipc .. "togglePage controlcenter audio"))
bind_key("session", mainMod .. " + Z", hl.dsp.exec_cmd(ipc .. "toggle session"))
bind_key("clipboard", mainMod .. " + V", hl.dsp.exec_cmd(ipc .. "toggle clipboard"))
bind_key("settings", mainMod .. " + I", hl.dsp.exec_cmd(ipc .. "toggle settings"))
bind_key("widget_editor", "", hl.dsp.exec_cmd(ipc .. "toggle widgeteditor"))
bind_key("lock", mainMod .. " + L", hl.dsp.exec_cmd(ipc .. "lock"))
bind_key("wallhaven", mainMod .. " + SHIFT + W", hl.dsp.exec_cmd(ipc .. "toggle wallhaven"))
bind_key("wallpaper_next", "", hl.dsp.exec_cmd(ipc .. "wallpaper next"))
bind_key("wallpaper_prev", "", hl.dsp.exec_cmd(ipc .. "wallpaper prev"))
bind_key("wallpaper_random", "", hl.dsp.exec_cmd(ipc .. "wallpaper random"))
bind_key("record", mainMod .. " + SHIFT + R", hl.dsp.exec_cmd(ipc .. "record"))
bind_key("workspaces_alt", "ALT + GRAVE", hl.dsp.exec_cmd(ipc .. "toggle workspaces"))
bind_key("workspaces", mainMod .. " + TAB", hl.dsp.exec_cmd(ipc .. "toggle workspaces"))
bind_key("screenshot", mainMod .. " + SHIFT + S", hl.dsp.exec_cmd(ipc .. "screenshot region"))
bind_key("screenshot_screen", "", hl.dsp.exec_cmd(ipc .. "screenshot screen"))
bind_key("screenshot_all", "", hl.dsp.exec_cmd(ipc .. "screenshot all"))
bind_key("screenshot_window", "", hl.dsp.exec_cmd(ipc .. "screenshot window"))
bind_key("toggle_dnd", "", hl.dsp.exec_cmd(ipc .. "dnd"))
bind_key("toggle_theme", "", hl.dsp.exec_cmd(ipc .. "theme"))
bind_key("cycle_power_profile", "", hl.dsp.exec_cmd(ipc .. "powerProfile"))

-- Custom Media, Audio & Brightness shortcuts (unbound by default; hardware XF86 keys remain bound below)
bind_key("media_play_pause", "", hl.dsp.exec_cmd(ipc .. "media play-pause"), { locked = true })
bind_key("media_next", "", hl.dsp.exec_cmd(ipc .. "media next"), { locked = true })
bind_key("media_prev", "", hl.dsp.exec_cmd(ipc .. "media prev"), { locked = true })
bind_key("media_stop", "", hl.dsp.exec_cmd(ipc .. "media stop"), { locked = true })
bind_key("volume_up", "", hl.dsp.exec_cmd(ipc .. "volume up"), { locked = true, repeating = true })
bind_key("volume_down", "", hl.dsp.exec_cmd(ipc .. "volume down"), { locked = true, repeating = true })
bind_key("volume_mute", "", hl.dsp.exec_cmd(ipc .. "volume mute"), { locked = true })
bind_key("brightness_up", "", hl.dsp.exec_cmd(ipc .. "brightness up"), { locked = true, repeating = true })
bind_key("brightness_down", "", hl.dsp.exec_cmd(ipc .. "brightness down"), { locked = true, repeating = true })

-- Move focus with mainMod + arrow keys
bind_key("focus_left", mainMod .. " + left", hl.dsp.focus({ direction = "left" }))
bind_key("focus_right", mainMod .. " + right", hl.dsp.focus({ direction = "right" }))
bind_key("focus_up", mainMod .. " + up", hl.dsp.focus({ direction = "up" }))
bind_key("focus_down", mainMod .. " + down", hl.dsp.focus({ direction = "down" }))

-- Resize active window with mainMod + ALT + arrow keys (50px) and + SHIFT for fine resize (10px)
bind_key("resize_left", mainMod .. " + ALT + left", hl.dsp.window.resize({ x = -50, y = 0, relative = true }), { repeating = true })
bind_key("resize_right", mainMod .. " + ALT + right", hl.dsp.window.resize({ x = 50, y = 0, relative = true }), { repeating = true })
bind_key("resize_up", mainMod .. " + ALT + up", hl.dsp.window.resize({ x = 0, y = -50, relative = true }), { repeating = true })
bind_key("resize_down", mainMod .. " + ALT + down", hl.dsp.window.resize({ x = 0, y = 50, relative = true }), { repeating = true })
bind_key("resize_fine_left", mainMod .. " + ALT + SHIFT + left", hl.dsp.window.resize({ x = -10, y = 0, relative = true }), { repeating = true })
bind_key("resize_fine_right", mainMod .. " + ALT + SHIFT + right", hl.dsp.window.resize({ x = 10, y = 0, relative = true }), { repeating = true })
bind_key("resize_fine_up", mainMod .. " + ALT + SHIFT + up", hl.dsp.window.resize({ x = 0, y = -10, relative = true }), { repeating = true })
bind_key("resize_fine_down", mainMod .. " + ALT + SHIFT + down", hl.dsp.window.resize({ x = 0, y = 10, relative = true }), { repeating = true })

-- Switch workspaces with mainMod + [0-9]
-- Move active window to a workspace with mainMod + SHIFT + [0-9]
for i = 1, 10 do
	local key = i % 10 -- 10 maps to key 0
	bind_key("ws_" .. i, mainMod .. " + " .. key, hl.dsp.focus({ workspace = i }))
	bind_key("move_ws_" .. i, mainMod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
end

bind_key("ws_next", "ALT + TAB", hl.dsp.focus({ workspace = "e+1" }))
bind_key("ws_prev", "ALT + SHIFT + TAB", hl.dsp.focus({ workspace = "e-1" }))
bind_key("move_ws_next", "ALT + CONTROL + TAB", hl.dsp.window.move({ workspace = "+1" }))
bind_key("move_ws_prev", "ALT + CONTROL + SHIFT + TAB", hl.dsp.window.move({ workspace = "-1" }))

-- Example special workspace (scratchpad)
bind_key("special_ws", mainMod .. " + A", hl.dsp.workspace.toggle_special("magic"))
bind_key("move_special_ws", mainMod .. " + SHIFT + A", hl.dsp.window.move({ workspace = "special:magic" }))

-- Scroll through existing workspaces with mainMod + scroll
bind_key("ws_scroll_down", mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
bind_key("ws_scroll_up", mainMod .. " + mouse_up", hl.dsp.focus({ workspace = "e-1" }))

-- Move/resize windows with mainMod + LMB/RMB and dragging
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Laptop multimedia keys for volume and LCD brightness
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd(ipc .. "volume up"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd(ipc .. "volume down"), { locked = true, repeating = true })
hl.bind("XF86AudioMute", hl.dsp.exec_cmd(ipc .. "volume mute"), { locked = true, repeating = true })
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd(ipc .. "mic"), { locked = true, repeating = true })
bind_key("mic_mouse", "mouse:275", hl.dsp.exec_cmd(ipc .. "mic"), { locked = true })
hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd(ipc .. "brightness up"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd(ipc .. "brightness down"), { locked = true, repeating = true })

-- Media playback keys
hl.bind("XF86AudioNext", hl.dsp.exec_cmd(ipc .. "media next"), { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd(ipc .. "media play-pause"), { locked = true })
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd(ipc .. "media play-pause"), { locked = true })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd(ipc .. "media prev"), { locked = true })

-- Controlled by "Fast wheel scroll binds" in Settings -> Keybindings (enabled by default: 15ms vs 300ms)
hl.config({
	binds = {
		scroll_event_delay = fast_scroll_binds and 15 or 300,
	},
})
