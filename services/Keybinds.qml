pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick
import qs.config
import qs.services

// Manages editable Hyprland keybindings stored in Config.o.keybindsJson and synced to ~/.config/hypr/hyprshell_keybinds.lua.
Singleton {
    id: root

    readonly property var sections: [
        "Session & windows",
        "Applications",
        "Shell panels & utilities",
        "Media, audio & brightness",
        "Focus & window resize",
        "Workspaces",
        "Numbered workspaces"
    ]

    readonly property var defs: {
        const list = [
            // Session & windows
            { id: "close_window", section: "Session & windows", title: "Close active window", def: "SUPER + C" },
            { id: "exit_hyprland", section: "Session & windows", title: "Exit Hyprland", def: "SUPER + M" },
            { id: "toggle_float", section: "Session & windows", title: "Toggle floating / tiling", def: "SUPER + B" },
            { id: "fullscreen", section: "Session & windows", title: "Toggle fullscreen", def: "SUPER + F" },
            { id: "maximize", section: "Session & windows", title: "Toggle maximize", def: "SUPER + G" },
            { id: "pseudo", section: "Session & windows", title: "Toggle pseudotile (dwindle)", def: "SUPER + P" },
            { id: "toggle_split", section: "Session & windows", title: "Toggle split direction (dwindle)", def: "SUPER + J" },

            // Applications
            { id: "terminal", section: "Applications", title: "Open terminal", def: "SUPER + T" },
            { id: "terminal_alt", section: "Applications", title: "Open terminal (alternate)", def: "CONTROL + ALT + T" },
            { id: "file_manager", section: "Applications", title: "Open file manager", def: "SUPER + E" },
            { id: "browser", section: "Applications", title: "Open web browser", def: "SUPER + W" },

            // Shell panels & utilities
            { id: "launcher", section: "Shell panels & utilities", title: "Application launcher", def: "SUPER + R" },
            { id: "workspaces", section: "Shell panels & utilities", title: "Workspace switcher", def: "SUPER + TAB" },
            { id: "workspaces_alt", section: "Shell panels & utilities", title: "Workspace switcher (alternate)", def: "ALT + GRAVE" },
            { id: "control_center", section: "Shell panels & utilities", title: "Control center", def: "SUPER + H" },
            { id: "cc_wifi", section: "Shell panels & utilities", title: "Control center: Wi-Fi menu", def: "" },
            { id: "cc_bluetooth", section: "Shell panels & utilities", title: "Control center: Bluetooth menu", def: "" },
            { id: "cc_mixer", section: "Shell panels & utilities", title: "Control center: Volume mixer", def: "" },
            { id: "notifications", section: "Shell panels & utilities", title: "Notification center", def: "SUPER + N" },
            { id: "clipboard", section: "Shell panels & utilities", title: "Clipboard history", def: "SUPER + V" },
            { id: "settings", section: "Shell panels & utilities", title: "Settings manager", def: "SUPER + I" },
            { id: "widget_editor", section: "Shell panels & utilities", title: "Desktop widget editor", def: "" },
            { id: "session", section: "Shell panels & utilities", title: "Session / power menu", def: "SUPER + Z" },
            { id: "lock", section: "Shell panels & utilities", title: "Lock screen", def: "SUPER + L" },
            { id: "wallhaven", section: "Shell panels & utilities", title: "Wallpaper browser (Wallhaven)", def: "SUPER + SHIFT + W" },
            { id: "wallpaper_next", section: "Shell panels & utilities", title: "Set next wallpaper", def: "" },
            { id: "wallpaper_prev", section: "Shell panels & utilities", title: "Set previous wallpaper", def: "" },
            { id: "wallpaper_random", section: "Shell panels & utilities", title: "Set random wallpaper", def: "" },
            { id: "screenshot", section: "Shell panels & utilities", title: "Screenshot region", def: "SUPER + SHIFT + S" },
            { id: "screenshot_screen", section: "Shell panels & utilities", title: "Screenshot active screen", def: "" },
            { id: "screenshot_all", section: "Shell panels & utilities", title: "Screenshot all screens", def: "" },
            { id: "screenshot_window", section: "Shell panels & utilities", title: "Screenshot active window", def: "" },
            { id: "record", section: "Shell panels & utilities", title: "Toggle screen recording", def: "SUPER + SHIFT + R" },
            { id: "toggle_dnd", section: "Shell panels & utilities", title: "Toggle Do Not Disturb", def: "" },
            { id: "toggle_theme", section: "Shell panels & utilities", title: "Toggle light / dark mode", def: "" },
            { id: "cycle_power_profile", section: "Shell panels & utilities", title: "Rotate power profiles", def: "" },
            { id: "mic_mouse", section: "Shell panels & utilities", title: "Toggle microphone mute (mouse)", def: "mouse:275" },

            // Media, audio & brightness
            { id: "media_play_pause", section: "Media, audio & brightness", title: "Play / pause media", def: "" },
            { id: "media_next", section: "Media, audio & brightness", title: "Next media track", def: "" },
            { id: "media_prev", section: "Media, audio & brightness", title: "Previous media track", def: "" },
            { id: "media_stop", section: "Media, audio & brightness", title: "Stop media", def: "" },
            { id: "volume_up", section: "Media, audio & brightness", title: "Volume up (slider scroll step)", def: "" },
            { id: "volume_down", section: "Media, audio & brightness", title: "Volume down (slider scroll step)", def: "" },
            { id: "volume_mute", section: "Media, audio & brightness", title: "Toggle volume mute", def: "" },
            { id: "brightness_up", section: "Media, audio & brightness", title: "Brightness up", def: "" },
            { id: "brightness_down", section: "Media, audio & brightness", title: "Brightness down", def: "" },

            // Focus & window resize
            { id: "focus_left", section: "Focus & window resize", title: "Move focus left", def: "SUPER + left" },
            { id: "focus_right", section: "Focus & window resize", title: "Move focus right", def: "SUPER + right" },
            { id: "focus_up", section: "Focus & window resize", title: "Move focus up", def: "SUPER + up" },
            { id: "focus_down", section: "Focus & window resize", title: "Move focus down", def: "SUPER + down" },
            { id: "resize_left", section: "Focus & window resize", title: "Shrink window width (−50 px)", def: "SUPER + ALT + left" },
            { id: "resize_right", section: "Focus & window resize", title: "Expand window width (+50 px)", def: "SUPER + ALT + right" },
            { id: "resize_up", section: "Focus & window resize", title: "Shrink window height (−50 px)", def: "SUPER + ALT + up" },
            { id: "resize_down", section: "Focus & window resize", title: "Expand window height (+50 px)", def: "SUPER + ALT + down" },
            { id: "resize_fine_left", section: "Focus & window resize", title: "Fine shrink width (−10 px)", def: "SUPER + ALT + SHIFT + left" },
            { id: "resize_fine_right", section: "Focus & window resize", title: "Fine expand width (+10 px)", def: "SUPER + ALT + SHIFT + right" },
            { id: "resize_fine_up", section: "Focus & window resize", title: "Fine shrink height (−10 px)", def: "SUPER + ALT + SHIFT + up" },
            { id: "resize_fine_down", section: "Focus & window resize", title: "Fine expand height (+10 px)", def: "SUPER + ALT + SHIFT + down" },

            // Workspaces
            { id: "ws_next", section: "Workspaces", title: "Next workspace", def: "ALT + TAB" },
            { id: "ws_prev", section: "Workspaces", title: "Previous workspace", def: "ALT + SHIFT + TAB" },
            { id: "ws_scroll_up", section: "Workspaces", title: "Previous workspace (scroll)", def: "SUPER + mouse_up" },
            { id: "ws_scroll_down", section: "Workspaces", title: "Next workspace (scroll)", def: "SUPER + mouse_down" },
            { id: "move_ws_next", section: "Workspaces", title: "Move window to next workspace", def: "ALT + CONTROL + TAB" },
            { id: "move_ws_prev", section: "Workspaces", title: "Move window to previous workspace", def: "ALT + CONTROL + SHIFT + TAB" },
            { id: "special_ws", section: "Workspaces", title: "Toggle scratchpad workspace", def: "SUPER + A" },
            { id: "move_special_ws", section: "Workspaces", title: "Move window to scratchpad workspace", def: "SUPER + SHIFT + A" }
        ];
        for (let i = 1; i <= 10; i++) {
            const k = String(i % 10);
            list.push({ id: "ws_" + i, section: "Numbered workspaces", title: "Switch to workspace " + i, def: "SUPER + " + k });
        }
        for (let i = 1; i <= 10; i++) {
            const k = String(i % 10);
            list.push({ id: "move_ws_" + i, section: "Numbered workspaces", title: "Move window to workspace " + i, def: "SUPER + SHIFT + " + k });
        }
        return list;
    }

    readonly property var defMap: {
        const m = {};
        for (const d of defs) m[d.id] = d;
        return m;
    }

    readonly property var overrides: {
        try {
            const p = JSON.parse(Config.o.keybindsJson || "{}");
            return (p && typeof p === "object" && !Array.isArray(p)) ? p : ({});
        } catch (e) {
            return ({});
        }
    }

    readonly property int modifiedCount: Object.keys(overrides).length
    property string capturingId: ""
    property int heldMods: 0
    property string lastError: ""
    readonly property bool applying: applyProc.running

    function defOf(id) {
        return defMap[id] ? defMap[id].def : "";
    }

    function get(id) {
        if (Object.prototype.hasOwnProperty.call(overrides, id))
            return String(overrides[id]);
        return defOf(id);
    }

    function isModified(id) {
        return get(id) !== defOf(id);
    }

    function canonical(spec) {
        if (!spec || typeof spec !== "string") return "";
        const s = spec.trim();
        if (!s) return "";
        const parts = s.split("+").map(p => p.trim()).filter(Boolean);
        if (!parts.length) return "";
        const mods = [];
        let key = "";
        for (let i = 0; i < parts.length; i++) {
            const u = parts[i].toUpperCase();
            if (i < parts.length - 1 && (u === "SUPER" || u === "WIN" || u === "META" || u === "MOD4")) {
                if (!mods.includes("SUPER")) mods.push("SUPER");
            } else if (i < parts.length - 1 && (u === "CONTROL" || u === "CTRL")) {
                if (!mods.includes("CONTROL")) mods.push("CONTROL");
            } else if (i < parts.length - 1 && (u === "ALT" || u === "MOD1")) {
                if (!mods.includes("ALT")) mods.push("ALT");
            } else if (i < parts.length - 1 && u === "SHIFT") {
                if (!mods.includes("SHIFT")) mods.push("SHIFT");
            } else {
                key = parts[i].toLowerCase();
            }
        }
        const order = ["SUPER", "CONTROL", "ALT", "SHIFT"];
        mods.sort((a, b) => order.indexOf(a) - order.indexOf(b));
        return mods.concat([key]).join(" + ");
    }

    function conflictsFor(id) {
        const cur = canonical(get(id));
        if (!cur) return [];
        const out = [];
        for (const d of defs) {
            if (d.id === id) continue;
            if (canonical(get(d.id)) === cur) out.push(d.title);
        }
        return out;
    }

    function normalizeInput(raw) {
        if (raw === null || raw === undefined) return null;
        const trimmed = String(raw).trim();
        if (trimmed === "") return "";
        if (!/^[A-Za-z0-9_+:\- ]{1,96}$/.test(trimmed)) return null;

        const parts = trimmed.split("+").map(p => p.trim()).filter(Boolean);
        if (!parts.length) return "";

        const mods = [];
        const rest = [];
        for (let i = 0; i < parts.length; i++) {
            const p = parts[i];
            const u = p.toUpperCase();
            if (i < parts.length - 1 && (u === "SUPER" || u === "WIN" || u === "META" || u === "MOD4")) {
                if (!mods.includes("SUPER")) mods.push("SUPER");
            } else if (i < parts.length - 1 && (u === "CONTROL" || u === "CTRL")) {
                if (!mods.includes("CONTROL")) mods.push("CONTROL");
            } else if (i < parts.length - 1 && (u === "ALT" || u === "MOD1")) {
                if (!mods.includes("ALT")) mods.push("ALT");
            } else if (i < parts.length - 1 && u === "SHIFT") {
                if (!mods.includes("SHIFT")) mods.push("SHIFT");
            } else {
                rest.push(p);
            }
        }
        if (rest.length !== 1) return null;

        const keyAliases = {
            "arrowleft": "left", "arrowright": "right", "arrowup": "up", "arrowdown": "down",
            "left": "left", "right": "right", "up": "up", "down": "down",
            "esc": "Escape", "escape": "Escape",
            "enter": "Return", "return": "Return",
            "tab": "TAB", "space": "space", "spacebar": "space",
            "grave": "GRAVE", "backtick": "GRAVE",
            "backspace": "BackSpace", "del": "Delete", "delete": "Delete",
            "ins": "Insert", "insert": "Insert",
            "pgup": "Prior", "pageup": "Prior", "prior": "Prior",
            "pgdn": "Next", "pagedown": "Next", "next": "Next",
            "home": "Home", "end": "End",
            "mouse4": "mouse:275", "mouse5": "mouse:276", "middleclick": "mouse:274",
            "mouse_up": "mouse_up", "scrollup": "mouse_up", "wheelup": "mouse_up",
            "mouse_down": "mouse_down", "scrolldown": "mouse_down", "wheeldown": "mouse_down",
            "mouse_left": "mouse_left", "scrollleft": "mouse_left", "wheelleft": "mouse_left",
            "mouse_right": "mouse_right", "scrollright": "mouse_right", "wheelright": "mouse_right"
        };
        let key = rest[0];
        const low = key.toLowerCase();
        if (Object.prototype.hasOwnProperty.call(keyAliases, low)) {
            key = keyAliases[low];
        } else if (/^[a-z]$/.test(key)) {
            key = key.toUpperCase();
        } else if (/^f([1-9]|1[0-9]|2[0-4])$/i.test(key)) {
            key = key.toUpperCase();
        }

        const order = ["SUPER", "CONTROL", "ALT", "SHIFT"];
        mods.sort((a, b) => order.indexOf(a) - order.indexOf(b));
        return mods.length ? (mods.join(" + ") + " + " + key) : key;
    }

    function pretty(spec) {
        if (!spec || spec.trim() === "") return "Disabled";
        const parts = spec.split("+").map(p => p.trim()).filter(Boolean);
        const prettyMap = {
            "SUPER": "Super", "CONTROL": "Ctrl", "CTRL": "Ctrl", "ALT": "Alt", "SHIFT": "Shift",
            "LEFT": "←", "RIGHT": "→", "UP": "↑", "DOWN": "↓",
            "GRAVE": "`", "TAB": "Tab", "RETURN": "Enter", "SPACE": "Space",
            "BACKSPACE": "Backspace", "ESCAPE": "Esc", "DELETE": "Delete", "INSERT": "Insert",
            "PRIOR": "PgUp", "NEXT": "PgDn", "HOME": "Home", "END": "End",
            "MINUS": "-", "EQUAL": "=", "BRACKETLEFT": "[", "BRACKETRIGHT": "]",
            "BACKSLASH": "\\", "SEMICOLON": ";", "APOSTROPHE": "'",
            "COMMA": ",", "PERIOD": ".", "SLASH": "/",
            "MOUSE:272": "Left Click", "MOUSE:273": "Right Click", "MOUSE:274": "Middle Click",
            "MOUSE:275": "Mouse4", "MOUSE:276": "Mouse5",
            "MOUSE_UP": "Scroll Up", "MOUSE_DOWN": "Scroll Down",
            "MOUSE_LEFT": "Scroll Left", "MOUSE_RIGHT": "Scroll Right"
        };
        return parts.map(p => {
            const u = p.toUpperCase();
            if (Object.prototype.hasOwnProperty.call(prettyMap, u)) return prettyMap[u];
            return p;
        }).join(" + ");
    }

    function modsPreview(mods) {
        const out = [];
        if (mods & Qt.MetaModifier) out.push("Super");
        if (mods & Qt.ControlModifier) out.push("Ctrl");
        if (mods & Qt.AltModifier) out.push("Alt");
        if (mods & Qt.ShiftModifier) out.push("Shift");
        return out.length ? (out.join(" + ") + " + …") : "Press keys, scroll, or Mouse4/5… (Esc cancels)";
    }

    function mouseEventToSpec(button, eventMods) {
        let keyName = "";
        if (button === Qt.MiddleButton) keyName = "mouse:274";
        else if (button === Qt.BackButton) keyName = "mouse:275";
        else if (button === Qt.ForwardButton) keyName = "mouse:276";
        else return null;

        const m = ((eventMods !== undefined && eventMods !== null) ? eventMods : 0) | heldMods;
        const mods = [];
        if (m & Qt.MetaModifier) mods.push("SUPER");
        if (m & Qt.ControlModifier) mods.push("CONTROL");
        if (m & Qt.AltModifier) mods.push("ALT");
        if (m & Qt.ShiftModifier) mods.push("SHIFT");
        return mods.length ? (mods.join(" + ") + " + " + keyName) : keyName;
    }

    function wheelEventToSpec(angleDelta, eventMods) {
        if (!angleDelta) return null;
        const dx = angleDelta.x || 0;
        const dy = angleDelta.y || 0;
        let keyName = "";
        if (Math.abs(dy) >= Math.abs(dx) && dy !== 0) {
            keyName = dy > 0 ? "mouse_up" : "mouse_down";
        } else if (dx !== 0) {
            keyName = dx > 0 ? "mouse_left" : "mouse_right";
        } else {
            return null;
        }

        const m = ((eventMods !== undefined && eventMods !== null) ? eventMods : 0) | heldMods;
        const mods = [];
        if (m & Qt.MetaModifier) mods.push("SUPER");
        if (m & Qt.ControlModifier) mods.push("CONTROL");
        if (m & Qt.AltModifier) mods.push("ALT");
        if (m & Qt.ShiftModifier) mods.push("SHIFT");
        return mods.length ? (mods.join(" + ") + " + " + keyName) : keyName;
    }

    // Standard Linux XKB evdev scancodes (+8) for physical fallback when non-Latin layout (ru/kz) or Shift-symbol is active
    readonly property var _scancodeMap: ({
        10: "1", 11: "2", 12: "3", 13: "4", 14: "5", 15: "6", 16: "7", 17: "8", 18: "9", 19: "0",
        20: "minus", 21: "equal", 22: "BackSpace", 23: "TAB",
        24: "Q", 25: "W", 26: "E", 27: "R", 28: "T", 29: "Y", 30: "U", 31: "I", 32: "O", 33: "P",
        34: "bracketleft", 35: "bracketright", 36: "Return",
        38: "A", 39: "S", 40: "D", 41: "F", 42: "G", 43: "H", 44: "J", 45: "K", 46: "L",
        47: "semicolon", 48: "apostrophe", 49: "GRAVE", 51: "backslash",
        52: "Z", 53: "X", 54: "C", 55: "V", 56: "B", 57: "N", 58: "M",
        59: "comma", 60: "period", 61: "slash", 65: "space"
    })

    function eventToSpec(ev) {
        const k = ev.key;
        const m = ev.modifiers;

        // Pure modifier keys: wait for non-modifier key
        if (k === Qt.Key_Shift || k === Qt.Key_Control || k === Qt.Key_Alt || k === Qt.Key_AltGr ||
            k === Qt.Key_Meta || k === Qt.Key_Super_L || k === Qt.Key_Super_R ||
            k === Qt.Key_Hyper_L || k === Qt.Key_Hyper_R || k === Qt.Key_CapsLock ||
            k === Qt.Key_NumLock || k === Qt.Key_ScrollLock || k === 0 || k === Qt.Key_unknown) {
            return null;
        }

        // Bare Escape cancels recording
        if (k === Qt.Key_Escape && !(m & (Qt.MetaModifier | Qt.ControlModifier | Qt.AltModifier | Qt.ShiftModifier))) {
            return "__cancel__";
        }

        const mods = [];
        if (m & Qt.MetaModifier) mods.push("SUPER");
        if (m & Qt.ControlModifier) mods.push("CONTROL");
        if (m & Qt.AltModifier) mods.push("ALT");
        if (m & Qt.ShiftModifier) mods.push("SHIFT");

        let keyName = "";
        if (k >= Qt.Key_A && k <= Qt.Key_Z) {
            keyName = String.fromCharCode(k);
        } else if (k >= Qt.Key_0 && k <= Qt.Key_9) {
            keyName = String.fromCharCode(k);
        } else if (k >= Qt.Key_F1 && k <= Qt.Key_F24) {
            keyName = "F" + (k - Qt.Key_F1 + 1);
        } else {
            switch (k) {
            case Qt.Key_Left: keyName = "left"; break;
            case Qt.Key_Right: keyName = "right"; break;
            case Qt.Key_Up: keyName = "up"; break;
            case Qt.Key_Down: keyName = "down"; break;
            case Qt.Key_Tab:
            case Qt.Key_Backtab: keyName = "TAB"; break;
            case Qt.Key_Return:
            case Qt.Key_Enter: keyName = "Return"; break;
            case Qt.Key_Space: keyName = "space"; break;
            case Qt.Key_Backspace: keyName = "BackSpace"; break;
            case Qt.Key_Escape: keyName = "Escape"; break;
            case Qt.Key_Delete: keyName = "Delete"; break;
            case Qt.Key_Insert: keyName = "Insert"; break;
            case Qt.Key_Home: keyName = "Home"; break;
            case Qt.Key_End: keyName = "End"; break;
            case Qt.Key_PageUp: keyName = "Prior"; break;
            case Qt.Key_PageDown: keyName = "Next"; break;
            case Qt.Key_Print: keyName = "Print"; break;
            case Qt.Key_Pause: keyName = "Pause"; break;
            case Qt.Key_QuoteLeft:
            case Qt.Key_AsciiTilde: keyName = "GRAVE"; break;
            case Qt.Key_Minus:
            case Qt.Key_Underscore: keyName = "minus"; break;
            case Qt.Key_Equal:
            case Qt.Key_Plus: keyName = "equal"; break;
            case Qt.Key_BracketLeft:
            case Qt.Key_BraceLeft: keyName = "bracketleft"; break;
            case Qt.Key_BracketRight:
            case Qt.Key_BraceRight: keyName = "bracketright"; break;
            case Qt.Key_Backslash:
            case Qt.Key_Bar: keyName = "backslash"; break;
            case Qt.Key_Semicolon:
            case Qt.Key_Colon: keyName = "semicolon"; break;
            case Qt.Key_Apostrophe:
            case Qt.Key_QuoteDbl: keyName = "apostrophe"; break;
            case Qt.Key_Comma:
            case Qt.Key_Less: keyName = "comma"; break;
            case Qt.Key_Period:
            case Qt.Key_Greater: keyName = "period"; break;
            case Qt.Key_Slash:
            case Qt.Key_Question: keyName = "slash"; break;
            case Qt.Key_Exclam: keyName = "1"; break;
            case Qt.Key_At: keyName = "2"; break;
            case Qt.Key_NumberSign: keyName = "3"; break;
            case Qt.Key_Dollar: keyName = "4"; break;
            case Qt.Key_Percent: keyName = "5"; break;
            case Qt.Key_AsciiCircum: keyName = "6"; break;
            case Qt.Key_Ampersand: keyName = "7"; break;
            case Qt.Key_Asterisk: keyName = "8"; break;
            case Qt.Key_ParenLeft: keyName = "9"; break;
            case Qt.Key_ParenRight: keyName = "0"; break;
            case Qt.Key_VolumeUp: keyName = "XF86AudioRaiseVolume"; break;
            case Qt.Key_VolumeDown: keyName = "XF86AudioLowerVolume"; break;
            case Qt.Key_VolumeMute: keyName = "XF86AudioMute"; break;
            case Qt.Key_MicMute: keyName = "XF86AudioMicMute"; break;
            case Qt.Key_MonBrightnessUp: keyName = "XF86MonBrightnessUp"; break;
            case Qt.Key_MonBrightnessDown: keyName = "XF86MonBrightnessDown"; break;
            case Qt.Key_AudioPlay: keyName = "XF86AudioPlay"; break;
            case Qt.Key_AudioPause: keyName = "XF86AudioPause"; break;
            case Qt.Key_AudioNext: keyName = "XF86AudioNext"; break;
            case Qt.Key_AudioPrevious: keyName = "XF86AudioPrev"; break;
            case Qt.Key_AudioStop: keyName = "XF86AudioStop"; break;
            default:
                if (ev.nativeScanCode && Object.prototype.hasOwnProperty.call(_scancodeMap, ev.nativeScanCode))
                    keyName = _scancodeMap[ev.nativeScanCode];
                break;
            }
        }

        if (!keyName) return null;
        return mods.length ? (mods.join(" + ") + " + " + keyName) : keyName;
    }

    function startCapture(id) {
        if (!id) return;
        capturingId = id;
        heldMods = 0;
        captureTimeout.restart();
        Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.submap('__hyprshell_capture')"]);
    }

    function stopCapture() {
        const wasCapturing = capturingId !== "";
        capturingId = "";
        heldMods = 0;
        captureTimeout.stop();
        if (wasCapturing) {
            Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.submap('reset')"]);
        }
    }

    Timer {
        id: captureTimeout
        interval: 15000
        onTriggered: root.stopCapture()
    }

    Connections {
        target: Config
        function onLoadedChanged() {
            if (Config.loaded && (root.modifiedCount > 0 || !Config.o.fastScrollBinds)) applyTimer.restart();
        }
    }

    Connections {
        target: Config.o
        function onFastScrollBindsChanged() {
            if (Config.loaded) applyTimer.restart();
        }
    }

    Component.onCompleted: {
        if (Config.loaded && (root.modifiedCount > 0 || !Config.o.fastScrollBinds)) applyTimer.restart();
    }

    Connections {
        target: Panels
        function onActiveChanged() {
            if (Panels.active !== "settings" && root.capturingId !== "") root.stopCapture();
        }
        function onLockedChanged() {
            if (Panels.locked && root.capturingId !== "") root.stopCapture();
        }
    }

    function _writeOverrides(nextObj) {
        Config.o.keybindsJson = JSON.stringify(nextObj);
        applyTimer.restart();
    }

    function set(id, rawSpec) {
        if (!defMap[id]) return false;
        const norm = normalizeInput(rawSpec);
        if (norm === null) {
            lastError = "Invalid shortcut format: “" + rawSpec + "”";
            return false;
        }
        lastError = "";
        const next = Object.assign({}, overrides);
        if (norm === defOf(id)) {
            delete next[id];
        } else {
            next[id] = norm;
        }
        _writeOverrides(next);
        return true;
    }

    function disable(id) {
        return set(id, "");
    }

    function reset(id) {
        if (!Object.prototype.hasOwnProperty.call(overrides, id)) return;
        lastError = "";
        const next = Object.assign({}, overrides);
        delete next[id];
        _writeOverrides(next);
    }

    function resetAll() {
        lastError = "";
        _writeOverrides({});
    }

    property string _pendingPayload: ""

    Timer {
        id: applyTimer
        interval: 120
        onTriggered: root.applyNow()
    }

    function applyNow() {
        const payload = Config.o.keybindsJson || "{}";
        const fastFlag = Config.o.fastScrollBinds ? "1" : "0";
        if (applyProc.running) {
            _pendingPayload = payload + "|" + fastFlag;
            return;
        }
        _pendingPayload = "";
        applyProc.command = ["python3", Quickshell.shellDir + "/scripts/apply-keybinds.py", payload, fastFlag];
        applyProc.running = true;
    }

    Process {
        id: applyProc
        stdout: StdioCollector {
            id: applyOut
        }
        onExited: (code) => {
            if (code === 2) {
                root.lastError = applyOut.text.trim();
            } else if (code !== 0) {
                root.lastError = "Failed to apply Hyprland keybindings (exit " + code + ").";
            } else {
                root.lastError = "";
            }
            if (root._pendingPayload !== "") {
                applyTimer.restart();
            }
        }
    }
}
