pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick

// Design tokens. The base is neutral; only highlights use `accent`.
Singleton {
    id: root

    readonly property var statics: ({
        // Dark palettes
        "nord":           { dark: true,  bg: "#2e3440", surface: "#3b4252", surface2: "#434c5e", text: "#eceff4", sub: "#a7b0c0", accent: "#88c0d0" },
        "gruvbox":        { dark: true,  bg: "#282828", surface: "#3c3836", surface2: "#504945", text: "#ebdbb2", sub: "#a89984", accent: "#d79921" },
        "mocha":          { dark: true,  bg: "#1e1e2e", surface: "#313244", surface2: "#45475a", text: "#cdd6f4", sub: "#a6adc8", accent: "#cba6f7" },
        "rosepine":       { dark: true,  bg: "#191724", surface: "#26233a", surface2: "#312e48", text: "#e0def4", sub: "#908caa", accent: "#ebbcba" },
        "tokyonight":     { dark: true,  bg: "#1a1b26", surface: "#24283b", surface2: "#292e42", text: "#c0caf5", sub: "#787c99", accent: "#7aa2f7" },
        "kanagawa":       { dark: true,  bg: "#1f1f28", surface: "#2a2a37", surface2: "#363646", text: "#dcd7ba", sub: "#938aa9", accent: "#7e9cd8" },
        // Light palettes
        "latte":          { dark: false, bg: "#eff1f5", surface: "#e6e9ef", surface2: "#ccd0da", text: "#4c4f69", sub: "#6c6f85", accent: "#8839ef" },
        "dawn":           { dark: false, bg: "#faf4ed", surface: "#fffaf3", surface2: "#f2e9e1", text: "#575279", sub: "#797593", accent: "#d7827e" },
        "gruvbox-light":  { dark: false, bg: "#fbf1c7", surface: "#f2e5bc", surface2: "#ebdbb2", text: "#3c3836", sub: "#665c54", accent: "#b57614" },
        "nord-light":     { dark: false, bg: "#eceff4", surface: "#e5e9f0", surface2: "#d8dee9", text: "#2e3440", sub: "#4c566a", accent: "#5e81ac" },
        "tokyonight-day": { dark: false, bg: "#e1e2e7", surface: "#d5d6db", surface2: "#c8c9ce", text: "#3760bf", sub: "#6172b0", accent: "#2e7de9" },
        "lotus":          { dark: false, bg: "#f2ecbc", surface: "#e7dba0", surface2: "#d5cea3", text: "#545464", sub: "#716e61", accent: "#4d699b" }
    })
    readonly property var darkThemes: ["none", "nord", "gruvbox", "mocha", "rosepine", "tokyonight", "kanagawa"]
    readonly property var lightThemes: ["none", "latte", "dawn", "gruvbox-light", "nord-light", "tokyonight-day", "lotus"]

    readonly property bool dark: Config.o.themeMode !== "light"
    readonly property string activeTheme: dark ? Config.o.darkTheme : Config.o.lightTheme
    readonly property var st: statics[activeTheme] ?? null

    // ---- user overrides (hot-reloaded JSON: any token below can be overridden) ----
    property var ov: ({})
    FileView {
        path: Config.dir + "/theme-overrides.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const parsed = JSON.parse(text());
                root.ov = (parsed && typeof parsed === "object" && !Array.isArray(parsed)) ? parsed : ({});
            } catch (e) {
                root.ov = ({});
            }
        }
        onLoadFailed: root.ov = ({})
    }
    function pick(key, fallback) {
        return (ov && Object.prototype.hasOwnProperty.call(ov, key) && ov[key] !== undefined && ov[key] !== null)
            ? ov[key]
            : fallback;
    }

    readonly property string currentWpExtractedAccent: {
        const wp = Config.o.wallpaper;
        const map = Config.wallpaperExtracted;
        const c = (wp && map && map[wp]) ? String(map[wp]) : "";
        return /^#[0-9a-fA-F]{6}$/.test(c) ? c : "";
    }
    readonly property string currentWpCustomAccent: {
        const wp = Config.o.wallpaper;
        const map = Config.wallpaperAccents;
        const raw = (wp && map && map[wp]) ? String(map[wp]) : "";
        if (raw === "auto") {
            return currentWpExtractedAccent || Config.o.wallpaperAccent || "#7aa2f7";
        }
        return /^#[0-9a-fA-F]{6}$/.test(raw) ? raw : "";
    }
    readonly property color defaultAppearanceAccent: Config.o.accentMode === "custom"
        ? Config.o.customAccent
        : (currentWpExtractedAccent || Config.o.wallpaperAccent || (st ? st.accent : "#7aa2f7"))

    readonly property color accent: pick("accent",
        currentWpCustomAccent !== "" ? currentWpCustomAccent : hex(defaultAppearanceAccent))
    readonly property color onAccent: luminance(accent) > 0.5 ? "#111111" : "#ffffff"
    readonly property color accentDim: Qt.rgba(accent.r, accent.g, accent.b, 0.18)
    readonly property color accentSoft: Qt.rgba(accent.r, accent.g, accent.b, 0.32)

    readonly property color bg:       pick("bg",       st ? st.bg       : (dark ? "#121214" : "#f4f4f6"))
    readonly property color surface:  pick("surface",  st ? st.surface  : (dark ? "#1c1c20" : "#ffffff"))
    readonly property color surface2: pick("surface2", st ? st.surface2 : (dark ? "#28282e" : "#e8e8ec"))
    readonly property color surface3: Qt.lighter(surface2, dark ? 1.25 : 0.96)
    readonly property color text:     pick("text",     st ? st.text     : (dark ? "#ececf0" : "#1b1b1f"))
    readonly property color subtext:  pick("subtext",  st ? st.sub      : (dark ? "#9a9aa6" : "#62626c"))
    readonly property color border:   Qt.rgba(text.r, text.g, text.b, 0.10)
    readonly property color hover:    Qt.rgba(text.r, text.g, text.b, 0.08)
    readonly property color danger:   "#f2555a"
    readonly property color warn:     "#f0b04a"
    readonly property color ok:       "#58c27d"

    readonly property real opacity: Config.o.panelOpacity
    readonly property color panel:        Qt.rgba(bg.r, bg.g, bg.b, opacity)
    readonly property color barPanel:     Qt.rgba(bg.r, bg.g, bg.b, Config.o.barOpacity)
    readonly property color dockPanel:    Qt.rgba(bg.r, bg.g, bg.b, Config.o.dockOpacity)
    readonly property color widgetsPanel: Qt.rgba(bg.r, bg.g, bg.b, Config.o.widgetsOpacity)
    readonly property color card:         Qt.rgba(surface.r, surface.g, surface.b, Math.min(1, opacity + 0.05))

    readonly property int radius:   pick("radius", Config.o.radius)
    readonly property int radiusS:  Math.max(4, Math.round(radius * 0.6))
    readonly property int radiusL:  Math.round(radius * 1.4)
    readonly property string font:  pick("font", Config.o.fontFamily)
    readonly property string iconFont: "MesloLGS Nerd Font Propo"
    readonly property real fs:      Config.o.fontScale
    readonly property int fsS: Math.round(11 * fs)
    readonly property int fsM: Math.round(13 * fs)
    readonly property int fsL: Math.round(17 * fs)
    readonly property int fsXL: Math.round(28 * fs)
    readonly property int fsHuge: Math.round(72 * fs)

    // ---- motion: every component uses these ----
    readonly property real speed: Config.o.animSpeed
    readonly property int animFast:   Math.round(120 * speed)
    readonly property int anim:       Math.round(220 * speed)
    readonly property int animSlow:   Math.round(380 * speed)
    readonly property var easeOut:    [0.23, 1, 0.32, 1, 1, 1]
    readonly property var easeInOut:  [0.65, 0.05, 0.36, 1, 1, 1]

    function luminance(c) { return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b; }
    function withAlpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a); }
    function hex(c) {
        const h = v => ("0" + Math.round(v * 255).toString(16)).slice(-2);
        return "#" + h(c.r) + h(c.g) + h(c.b);
    }

    // Push the palette into GTK / Qt / KDE / Hyprland whenever it changes.
    property string _lastAppliedSig: ""
    readonly property string sig: hex(accent) + hex(bg) + hex(surface) + hex(text) + dark + Config.o.iconTheme + Config.o.cursorTheme + Config.o.cursorSize + Config.o.syncToolkits
    onSigChanged: if (Config.loaded && sig !== _lastAppliedSig) applyTimer.restart()
    Timer {
        id: applyTimer
        interval: 500
        onTriggered: {
            if (!Config.loaded || root.sig === root._lastAppliedSig) return;
            root._lastAppliedSig = root.sig;
            Quickshell.execDetached(["python3", Quickshell.shellDir + "/scripts/apply-theme.py",
                root.dark ? "dark" : "light", root.hex(root.accent), root.hex(root.bg), root.hex(root.surface),
                root.hex(root.text), Config.o.iconTheme, Config.o.cursorTheme, String(Config.o.cursorSize),
                Config.o.syncToolkits ? "1" : "0"]);
        }
    }
    Connections { target: Config; function onLoadedChanged() { if (Config.loaded) applyTimer.restart(); } }
}
