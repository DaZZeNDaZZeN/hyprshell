pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick

// Persistent user settings, stored in ~/.config/hyprshell/config.json.
// Everything the Settings Manager edits lives on `Config.o`.
Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property string dir: home + "/.config/hyprshell"
    readonly property alias o: adapter
    property bool loaded: false

    readonly property var wallpaperAccents: {
        try {
            const p = JSON.parse(adapter.wallpaperAccentsJson || "{}");
            return (p && typeof p === "object" && !Array.isArray(p)) ? p : ({});
        } catch (e) {
            return ({});
        }
    }
    readonly property var wallpaperExtracted: {
        try {
            const p = JSON.parse(adapter.wallpaperExtractedJson || "{}");
            return (p && typeof p === "object" && !Array.isArray(p)) ? p : ({});
        } catch (e) {
            return ({});
        }
    }

    function enforcePermissions() {
        Quickshell.execDetached(["sh", "-c",
            "umask 077 && mkdir -p -m 700 -- \"$1\" && chmod 700 -- \"$1\" 2>/dev/null; " +
            "for f in \"$1/config.json\" \"$1/widgets.json\" \"$1/theme-overrides.json\" \"$1/colors.json\"; do " +
            "[ -f \"$f\" ] && [ ! -L \"$f\" ] && chmod 600 -- \"$f\" 2>/dev/null; done; exit 0",
            "sh", root.dir]);
    }
    property double _lastSelfWrite: 0
    function save() {
        _lastSelfWrite = Date.now();
        file.writeAdapter();
    }

    Timer {
        id: writeDebounce
        interval: 80
        onTriggered: root.save()
    }

    FileView {
        id: file
        path: root.dir + "/config.json"
        watchChanges: true
        printErrors: false
        onFileChanged: {
            if (writeDebounce.running || (Date.now() - root._lastSelfWrite) < 350) return;
            reload();
        }
        onAdapterUpdated: if (root.loaded) writeDebounce.restart()
        onLoaded: {
            if (adapter.staticTheme && adapter.staticTheme !== "none") {
                if (adapter.staticTheme === "latte") adapter.lightTheme = "latte";
                else if (adapter.darkTheme === "none") adapter.darkTheme = adapter.staticTheme;
                adapter.staticTheme = "none";
            }
            if (adapter.dockShowLauncher && adapter.dockLauncherPosition === "pinned" && !adapter.dockPinned.includes("@launcher")) {
                adapter.dockPinned = ["@launcher"].concat(adapter.dockPinned);
            } else if ((!adapter.dockShowLauncher || adapter.dockLauncherPosition !== "pinned") && adapter.dockPinned.includes("@launcher")) {
                adapter.dockPinned = adapter.dockPinned.filter(p => p !== "@launcher");
            }
            root.loaded = true;
        }
        onLoadFailed: error => { writeAdapter(); root.loaded = true; root.enforcePermissions(); }

        adapter: JsonAdapter {
            id: adapter

            // ---- appearance ----
            property string themeMode: "dark"          // dark | light
            property string darkTheme: "none"          // none | nord | gruvbox | mocha | rosepine | tokyonight | kanagawa
            property string lightTheme: "none"         // none | latte | dawn | gruvbox-light | nord-light | tokyonight-day | lotus
            property string staticTheme: "none"        // legacy migration key
            property string accentMode: "wallpaper"    // wallpaper | custom
            property string customAccent: "#7aa2f7"
            property string wallpaperAccent: "#7aa2f7"
            property string wallpaperAccentsJson: "{}"   // JSON map: wallpaperPath -> custom "#rrggbb"
            property string wallpaperExtractedJson: "{}" // JSON map: wallpaperPath -> auto-extracted "#rrggbb"
            property int radius: 16
            property real panelOpacity: 0.92
            property real barOpacity: 0.92
            property real dockOpacity: 0.92
            property real widgetsOpacity: 0.92
            property bool previewAntialiasing: true   // supersampling + smooth mipmap filtering on window previews
            property real previewBlur: 0.03            // 0 = off, 0.03 = subtle anti-aliasing blur (3%), 1 = strong blur
            property real animSpeed: 1.0               // 1 = default, 0 = instant
            property string fontFamily: "Noto Sans"
            property real fontScale: 1.0
            property string iconTheme: ""              // empty -> breeze / breeze-dark
            property string cursorTheme: "capitaine-cursors"
            property int cursorSize: 24
            property bool syncToolkits: true

            // ---- bar ----
            property bool barEnabled: true
            property string barPosition: "top"         // top | bottom
            property bool barFloating: true
            property bool barAutoHide: false
            property bool barKeepOnEmpty: false
            property int barHeight: 38
            property bool barShowTitle: true
            property bool barShowTray: true
            property bool barShowMedia: true
            property bool barShowLayout: true
            property bool barClock24h: true
            property bool barSeconds: false
            property bool barScrollVolume: true
            property int barScrollStep: 5
            property bool barRightClickCc: true
            property string barMonitors: "all"         // all | primary

            // ---- dock ----
            property bool dockEnabled: true
            property bool dockFloating: true
            property bool dockAutoHide: true
            property bool dockKeepOnEmpty: true
            property int dockIconSize: 44
            property string dockOrder: "workspace"     // workspace | pinned
            property bool dockShowLauncher: false
            property string dockLauncherPosition: "pinned" // left | right | pinned
            property var dockPinned: ["firefox", "org.kde.dolphin", "kitty"]

            // ---- launcher ----
            property string webSearchUrl: "https://duckduckgo.com/?q="
            property var launcherUsage: ({})

            // ---- notifications ----
            property bool dnd: false
            property int notifTimeout: 6000
            property string notifPosition: "top-right"

            // ---- osd ----
            property bool osdEnabled: true
            property int osdTimeout: 1600
            property bool osdVolume: true
            property bool osdMic: true
            property bool osdBrightness: true
            property bool osdMedia: true
            property bool osdLayout: true
            property bool osdLockKeys: true
            property bool osdDnd: true

            // ---- desktop widgets ----
            property bool widgetsEnabled: true
            property string widgetsPosition: "top-left" // top-left | top-center | top-right | left-center | center | right-center | bottom-left | bottom-center | bottom-right
            property bool widgetClock: true
            property bool widgetWeather: true
            property bool widgetSystem: true
            property bool widgetMedia: true
            property bool widgetLinks: true
            property string weatherCity: ""            // empty -> auto location
            property bool weatherFahrenheit: false
            property var appLinks: ["firefox", "org.kde.dolphin", "kitty", "systemsettings"]

            // ---- wallpaper ----
            property string wallpaper: ""
            property string wallpaperDir: Quickshell.env("HOME") + "/Pictures/Wallpapers"
            property string wallpaperFill: "crop"      // crop | fit | stretch
            property bool slideshow: false
            property int slideshowMinutes: 30
            property string wallhavenApiKey: ""

            // ---- sliders & media ----
            property int sliderScrollStep: 3
            property int mediaSeekStep: 5
            property bool widgetMediaOverrideScroll: false
            property int widgetMediaVolumeStep: 3
            property int widgetMediaSeekStep: 5

            // ---- misc ----
            property string terminal: "kitty"
            property string browser: "firefox"
            property string fileManager: "dolphin"
            property bool lockOnSuspend: true
            property bool sleepOnLidClose: true        // false = hold systemd-logind handle-lid-switch inhibitor lock
            property bool fastScrollBinds: true        // true = 15ms scroll_event_delay in Hyprland, false = 300ms default
            property string keybindsJson: "{}"         // JSON map: keybindId -> Hyprland Lua key spec ("" = disabled)
        }
    }

    Component.onCompleted: enforcePermissions()
}
