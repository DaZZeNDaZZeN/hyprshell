import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.config
import qs.components
import qs.services

// Settings Manager: every shell feature is configurable here, no file editing needed.
Variants {
    model: Quickshell.screens

    PanelOverlay {
        id: win
        required property var modelData
        screen: modelData
        name: "settings"
        scrimOpacity: 0.45
        property string page: "appearance"
        readonly property var pages: [
            { id: "appearance", label: "Appearance", glyph: "\uf1fc" },
            { id: "wallpaper", label: "Wallpaper", glyph: "\uf03e" },
            { id: "bar", label: "Bar", glyph: "\uf0c9" },
            { id: "dock", label: "Dock", glyph: "\uf108" },
            { id: "widgets", label: "Desktop widgets", glyph: "\uf009" },
            { id: "notifs", label: "Notifications & OSD", glyph: "\uf0f3" },
            { id: "keys", label: "Keybindings", glyph: "\uf11c" },
            { id: "system", label: "System", glyph: "\uf013" },
        ]
        onOpenChanged: {
            if (open) {
                page = Panels.page || page;
                Wallpaper.refresh();
            } else {
                Keybinds.stopCapture();
                keysPage.editingId = "";
            }
        }
        onPageChanged: {
            if (page !== "keys") {
                Keybinds.stopCapture();
                keysPage.editingId = "";
            }
        }

        readonly property var o: Config.o

        component Section: Label { Layout.topMargin: 14; text: ""; color: Theme.accent; font.pixelSize: Theme.fsS + 1; font.weight: Font.DemiBold; font.capitalization: Font.AllUppercase; font.letterSpacing: 1 }
        component Page: Flickable {
            id: pg
            property string key
            default property alias items: col.data
            anchors.fill: parent
            contentHeight: col.implicitHeight + 40
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            opacity: win.page === key ? 1 : 0
            visible: opacity > 0.01
            transform: Translate { y: win.page === pg.key ? 0 : 16; Behavior on y { NumberAnimation { duration: Theme.animSlow; easing.type: Easing.OutQuint } } }
            Behavior on opacity { NumberAnimation { duration: Theme.anim } }
            ColumnLayout { id: col; x: 28; y: 20; width: pg.width - 56; spacing: 0 }
        }
        component Sw: Toggle { }
        component Sl: Slider { implicitWidth: 200 }

        PopupCard {
            id: card
            shown: win.open
            width: Math.min(parent.width - 80, 1000); height: Math.min(parent.height - 80, 700)
            anchors.centerIn: parent
            slideY: 20
            clip: true

            Rectangle {
                id: side
                x: 1; y: 1
                width: 232; height: parent.height - 2
                radius: Math.max(0, card.radius - 1)
                color: Theme.surface
                Rectangle {
                    anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
                    width: parent.radius
                    color: parent.color
                }
                Label { x: 22; y: 22; text: "Settings"; font.pixelSize: Theme.fsXL - 4; font.weight: Font.Bold }
                Column {
                    x: 12; y: 76; width: parent.width - 24; spacing: 4
                    Repeater {
                        model: win.pages
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool cur: win.page === modelData.id
                            width: parent.width; height: 40; radius: Theme.radiusS + 2
                            color: cur ? Theme.accent : (sm.containsMouse ? Theme.hover : "transparent")
                            Behavior on color { ColorAnimation { duration: Theme.animFast } }
                            Row { x: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 12
                                Icon { width: 18; text: modelData.glyph; font.pixelSize: 14; tint: cur ? Theme.onAccent : Theme.subtext }
                                Label { text: modelData.label; color: cur ? Theme.onAccent : Theme.text; font.weight: cur ? Font.DemiBold : Font.Normal } }
                            MouseArea { id: sm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.page = modelData.id }
                        }
                    }
                }
                IconButton { anchors { left: parent.left; bottom: parent.bottom; margins: 14 } glyph: "\uf00d"; size: 34; onClicked: Panels.close() }
            }
            Item {
                anchors { left: side.right; right: parent.right; top: parent.top; bottom: parent.bottom }

                // ================= Appearance =================
                Page {
                    key: "appearance"
                    Section { text: "Theme" }
                    SettingRow { title: "Mode"; desc: "Toggle between your selected dark and light themes."
                        Segmented { options: [{ label: "Dark", value: "dark" }, { label: "Light", value: "light" }]; current: win.o.themeMode
                            onPicked: v => win.o.themeMode = v } }
                    SettingRow { title: "Dark theme"; desc: "Palette used when dark mode is active."
                        Flow { width: 410; spacing: 6
                            Repeater { model: Theme.darkThemes
                                delegate: Chip { required property var modelData; text: modelData === "none" ? "Neutral" : modelData; active: win.o.darkTheme === modelData
                                    onClicked: { win.o.darkTheme = modelData; win.o.themeMode = "dark"; } } } } }
                    SettingRow { title: "Light theme"; desc: "Palette used when light mode is active."
                        Flow { width: 410; spacing: 6
                            Repeater { model: Theme.lightThemes
                                delegate: Chip { required property var modelData; text: modelData === "none" ? "Neutral" : modelData; active: win.o.lightTheme === modelData
                                    onClicked: { win.o.lightTheme = modelData; win.o.themeMode = "light"; } } } } }
                    Section { text: "Default accent color" }
                    SettingRow { title: "Default source"; desc: "Default accent used when the active wallpaper does not define its own custom accent color."
                        Segmented { options: [{ label: "From wallpaper", value: "wallpaper" }, { label: "Custom", value: "custom" }]; current: win.o.accentMode; onPicked: v => win.o.accentMode = v } }
                    SettingRow {
                        title: "Active accent"
                        desc: Theme.currentWpCustomAccent !== ""
                            ? (Theme.hex(Theme.accent) + " · Custom accent for current wallpaper (Appearance default: " + Theme.hex(Theme.defaultAppearanceAccent) + ")")
                            : (Theme.hex(Theme.accent) + " · Following Appearance default")
                        Rectangle { width: 40; height: 28; radius: 8; color: Theme.accent; border.width: 1; border.color: Theme.border }
                        Button {
                            visible: Theme.currentWpCustomAccent !== ""
                            text: "Reset wallpaper accent"
                            glyph: "\uf0e2"
                            onClicked: Wallpaper.setCustomAccent(Wallpaper.current, "")
                        }
                        Button { text: "Re-extract"; glyph: "\uf021"; onClicked: Wallpaper.extract(Config.o.wallpaper) }
                    }
                    SettingRow { title: "Default custom accent"; desc: "Used when Default source is Custom and the wallpaper has no custom accent. Hex like #7aa2f7."
                        Row { spacing: 6
                            Repeater { model: ["#7aa2f7", "#f7768e", "#9ece6a", "#e0af68", "#bb9af7", "#7dcfff", "#ff9e64", "#ebbcba"]
                                delegate: Rectangle { required property var modelData; width: 24; height: 24; radius: 12; color: modelData
                                    border.width: win.o.customAccent === modelData ? 2 : 0; border.color: Theme.text
                                    scale: sw.containsMouse ? 1.15 : 1; Behavior on scale { NumberAnimation { duration: Theme.animFast } }
                                    MouseArea { id: sw; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { win.o.customAccent = modelData; win.o.accentMode = "custom"; } } } }
                            TextField { width: 100; height: 30; text: win.o.customAccent; onAccepted: { if (/^#[0-9a-fA-F]{6}$/.test(text.trim())) { win.o.customAccent = text.trim().toLowerCase(); win.o.accentMode = "custom"; } } } } }
                    Section { text: "Style" }
                    SettingRow { title: "Corner radius"; desc: win.o.radius + " px"; Sl { value: win.o.radius; max: 28; onMoved: v => win.o.radius = Math.round(v) } }
                    SettingRow { title: "Panel opacity"; desc: Math.round(win.o.panelOpacity * 100) + "% (popups & overlays)"; Sl { value: win.o.panelOpacity - 0.1; max: 0.9; onMoved: v => win.o.panelOpacity = Math.round((v + 0.1) * 100) / 100 } }
                    SettingRow { title: "Top bar opacity"; desc: Math.round(win.o.barOpacity * 100) + "%"; Sl { value: win.o.barOpacity - 0.1; max: 0.9; onMoved: v => win.o.barOpacity = Math.round((v + 0.1) * 100) / 100 } }
                    SettingRow { title: "Dock opacity"; desc: Math.round(win.o.dockOpacity * 100) + "%"; Sl { value: win.o.dockOpacity - 0.1; max: 0.9; onMoved: v => win.o.dockOpacity = Math.round((v + 0.1) * 100) / 100 } }
                    SettingRow { title: "Desktop widgets opacity"; desc: Math.round(win.o.widgetsOpacity * 100) + "%"; Sl { value: win.o.widgetsOpacity - 0.1; max: 0.9; onMoved: v => win.o.widgetsOpacity = Math.round((v + 0.1) * 100) / 100 } }
                    SettingRow {
                        title: "Window preview anti-aliasing"
                        desc: "Supersampled mipmap smoothing on Dock & Workspace Switcher miniatures"
                        Sw { checked: win.o.previewAntialiasing; onToggled: v => win.o.previewAntialiasing = v }
                    }
                    SettingRow {
                        title: "Window preview blur"
                        desc: (win.o.previewBlur <= 0.005 ? (win.o.previewAntialiasing ? "Off (anti-aliased only)" : "Off") : Math.round(win.o.previewBlur * 100) + "%") + " · Dock & Workspace Switcher miniatures"
                        Sl { value: win.o.previewBlur; max: 1.0; onMoved: v => win.o.previewBlur = Math.round(v * 100) / 100 }
                    }
                    SettingRow { title: "Animation speed"; desc: win.o.animSpeed <= 0.01 ? "Off" : win.o.animSpeed.toFixed(1) + "×"; Sl { value: win.o.animSpeed; max: 2; onMoved: v => win.o.animSpeed = Math.round(v * 10) / 10 } }
                    SettingRow { title: "Font family"; TextField { width: 200; text: win.o.fontFamily; onAccepted: win.o.fontFamily = text } }
                    SettingRow { title: "Font size"; desc: Math.round(win.o.fontScale * 100) + "%"; Sl { value: win.o.fontScale - 0.8; max: 0.6; onMoved: v => win.o.fontScale = Math.round((v + 0.8) * 20) / 20 } }
                    Section { text: "Qt & GTK integration" }
                    SettingRow { title: "Sync toolkits"; desc: "Apply colors, accent, dark/light, icons and cursor to GTK 3/4, Qt (qt6ct) and KDE apps."
                        Sw { checked: win.o.syncToolkits; onToggled: v => win.o.syncToolkits = v } }
                    SettingRow { title: "Icon theme"; desc: "Empty = breeze (light) / breeze-dark (dark)"; TextField { width: 200; text: win.o.iconTheme; onAccepted: win.o.iconTheme = text } }
                    SettingRow { title: "Cursor theme"; TextField { width: 200; text: win.o.cursorTheme; onAccepted: win.o.cursorTheme = text } }
                    SettingRow { title: "Cursor size"; desc: win.o.cursorSize + " px"; Sl { value: win.o.cursorSize - 16; max: 48; onMoved: v => win.o.cursorSize = Math.round((v + 16) / 4) * 4 } }
                    Section { text: "Custom styling" }
                    SettingRow { title: "Theme overrides"; desc: "JSON file that overrides any design token (accent, bg, surface, text, radius, font…). Hot-reloaded."
                        Button { text: "Open"; glyph: "\uf044"; onClicked: Quickshell.execDetached(["sh", "-c", "umask 077 && mkdir -p -m 700 -- \"$1\" && f=\"$1/theme-overrides.json\"; [ -L \"$f\" ] && exit 1; [ -f \"$f\" ] || printf '{}\\n' > \"$f\"; chmod 600 -- \"$f\" 2>/dev/null; exec xdg-open \"$f\"", "sh", Config.dir]) } }
                    SettingRow { title: "Custom GTK CSS"; desc: "Appended to GTK 3/4 gtk.css whenever the theme is applied."
                        Button { text: "Edit"; glyph: "\uf044"; onClicked: Quickshell.execDetached(["sh", "-c", "umask 077 && mkdir -p -m 700 -- \"$1\" && f=\"$1/custom-gtk.css\"; [ -L \"$f\" ] && exit 1; [ -f \"$f\" ] || printf '/* your CSS */\\n' > \"$f\"; chmod 600 -- \"$f\" 2>/dev/null; exec xdg-open \"$f\"", "sh", Config.dir]) } }
                }

                // ================= Wallpaper =================
                Page {
                    id: wallpaperPage
                    key: "wallpaper"
                    Section { text: "Current" }
                    Rectangle {
                        Layout.fillWidth: true; Layout.preferredHeight: 180; radius: Theme.radius; color: Theme.surface2; clip: true
                        Image { anchors.fill: parent; source: win.visible && wallpaperPage.visible && Wallpaper.current ? "file://" + Wallpaper.current : ""; fillMode: Image.PreserveAspectCrop; sourceSize: Qt.size(900, 360); asynchronous: true; cache: false }
                        Rectangle { anchors { left: parent.left; bottom: parent.bottom; margins: 10 } height: 28; width: ct.implicitWidth + 20; radius: 14; color: "#aa000000"
                            Label { id: ct; anchors.centerIn: parent; color: "white"; text: Wallpaper.current.split("/").pop(); font.pixelSize: Theme.fsS } }
                    }
                    Row { Layout.topMargin: 12; spacing: 8
                        Button { text: "Browse Wallhaven"; glyph: "\uf002"; primary: true; onClicked: Panels.open("wallhaven") }
                        Button { text: "Random"; glyph: "\uf074"; onClicked: Wallpaper.random() }
                        Button { text: "Next"; glyph: "\uf051"; onClicked: Wallpaper.next() }
                        Button { text: "Refresh"; glyph: "\uf021"; onClicked: Wallpaper.refresh() }
                        Button { text: "Widget Editor"; glyph: "\uf009"; onClicked: Panels.open("widgeteditor") } }
                    SettingRow {
                        title: "Widget preset for current wallpaper"
                        desc: (WidgetPresets.wallpaperMap && WidgetPresets.wallpaperMap[Wallpaper.current])
                            ? ("Assigned: " + (WidgetPresets.presets[WidgetPresets.wallpaperMap[Wallpaper.current]]?.name ?? "Default"))
                            : "Unassigned — automatically using Default preset"
                        Flow {
                            width: 380; spacing: 6
                            Repeater {
                                model: win.visible && wallpaperPage.visible ? WidgetPresets.presetList : []
                                delegate: Chip {
                                    required property var modelData
                                    text: modelData.id === "default" ? "Default" : modelData.name
                                    active: WidgetPresets.presetForWallpaper(Wallpaper.current) === modelData.id
                                    onClicked: WidgetPresets.assignPresetToWallpaper(Wallpaper.current, modelData.id)
                                }
                            }
                        }
                    }
                    SettingRow {
                        title: "Accent color for current wallpaper"
                        readonly property string wpHex: Wallpaper.customAccentFor(Wallpaper.current)
                        desc: Wallpaper.isExtractedAccent(Wallpaper.current)
                            ? ("Extracted from image: " + wpHex)
                            : (wpHex !== ""
                                ? ("Custom for this wallpaper: " + wpHex)
                                : ("Not set — using Appearance default (" + Theme.hex(Theme.defaultAppearanceAccent) + ")"))
                        Column {
                            spacing: 6
                            Row {
                                spacing: 6
                                Chip {
                                    implicitHeight: 26
                                    text: "Default"
                                    active: Wallpaper.isDefaultAccent(Wallpaper.current)
                                    onClicked: Wallpaper.setCustomAccent(Wallpaper.current, "")
                                }
                                Chip {
                                    implicitHeight: 26
                                    glyph: "\uf1fb"
                                    text: "Extract from image"
                                    active: Wallpaper.isExtractedAccent(Wallpaper.current)
                                    onClicked: Wallpaper.setCustomAccent(Wallpaper.current, "auto")
                                }
                                TextField {
                                    id: wpAccentInput
                                    width: 100; height: 28
                                    placeholder: "#7aa2f7"
                                    text: Wallpaper.manualAccentFor(Wallpaper.current)
                                    onAccepted: {
                                        const v = text.trim();
                                        if (v === "" || /^#[0-9a-fA-F]{6}$/.test(v))
                                            Wallpaper.setCustomAccent(Wallpaper.current, v);
                                    }
                                }
                                Button {
                                    text: "Set"
                                    implicitHeight: 28
                                    onClicked: {
                                        const v = wpAccentInput.text.trim();
                                        if (v === "" || /^#[0-9a-fA-F]{6}$/.test(v))
                                            Wallpaper.setCustomAccent(Wallpaper.current, v);
                                    }
                                }
                            }
                            Row {
                                spacing: 6
                                Repeater {
                                    model: ["#7aa2f7", "#f7768e", "#9ece6a", "#e0af68", "#bb9af7", "#7dcfff", "#ff9e64", "#ebbcba", "#58c27d", "#88c0d0"]
                                    delegate: Rectangle {
                                        required property string modelData
                                        readonly property bool isCur: Wallpaper.manualAccentFor(Wallpaper.current).toLowerCase() === modelData.toLowerCase()
                                        width: 22; height: 22; radius: 11; color: modelData
                                        border.width: isCur ? 2.5 : 1
                                        border.color: isCur ? Theme.text : Theme.border
                                        scale: wpSwMa.containsMouse ? 1.15 : 1
                                        Behavior on scale { NumberAnimation { duration: Theme.animFast } }
                                        MouseArea {
                                            id: wpSwMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: Wallpaper.setCustomAccent(Wallpaper.current, modelData)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Section { text: "Behaviour" }
                    SettingRow { title: "Fill mode"; Segmented { options: [{ label: "Crop", value: "crop" }, { label: "Fit", value: "fit" }, { label: "Stretch", value: "stretch" }]; current: win.o.wallpaperFill; onPicked: v => win.o.wallpaperFill = v } }
                    SettingRow { title: "Slideshow"; desc: "Rotate through wallpapers in the folder."
                        Sw { checked: win.o.slideshow; onToggled: v => win.o.slideshow = v } }
                    SettingRow { title: "Slideshow interval"; desc: win.o.slideshowMinutes + " min"; Sl { value: win.o.slideshowMinutes; max: 120; onMoved: v => win.o.slideshowMinutes = Math.max(1, Math.round(v)) } }
                    SettingRow { title: "Wallpaper folder"; TextField { width: 260; text: win.o.wallpaperDir; onAccepted: { if (text.trim().startsWith("/")) { win.o.wallpaperDir = text.trim(); Wallpaper.refresh(); } } } }
                    SettingRow { title: "Wallhaven API key"; desc: "Optional. Needed for NSFW content and your account's settings."
                        TextField { width: 260; echoMode: TextInput.Password; text: win.o.wallhavenApiKey; onAccepted: win.o.wallhavenApiKey = text } }
                    Section { text: "Library (" + Wallpaper.files.length + ")" }
                    Flow {
                        Layout.fillWidth: true; spacing: 10
                        Repeater {
                            model: win.visible && wallpaperPage.visible ? Wallpaper.files : []
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool cur: modelData === Wallpaper.current
                                width: 150; height: 92; radius: Theme.radiusS + 2; color: Theme.surface2; clip: true
                                border.width: cur ? 3 : 0; border.color: Theme.accent
                                scale: wm.containsMouse ? 1.04 : 1; Behavior on scale { NumberAnimation { duration: Theme.anim; easing.type: Easing.OutCubic } }
                                Image { anchors.fill: parent; source: "file://" + modelData; fillMode: Image.PreserveAspectCrop; sourceSize: Qt.size(300, 184); asynchronous: true; cache: false }
                                Rectangle {
                                    readonly property string cAcc: Wallpaper.customAccentFor(modelData)
                                    visible: cAcc !== ""
                                    anchors { right: parent.right; top: parent.top; margins: 6 }
                                    width: 14; height: 14; radius: 7
                                    color: cAcc !== "" ? cAcc : "transparent"
                                    border.width: 1.5; border.color: "#ffffff"
                                }
                                MouseArea { id: wm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Wallpaper.apply(modelData) }
                            }
                        }
                    }
                }

                // ================= Bar =================
                Page {
                    key: "bar"
                    Section { text: "Status bar" }
                    SettingRow { title: "Enable bar"; Sw { checked: win.o.barEnabled; onToggled: v => win.o.barEnabled = v } }
                    SettingRow { title: "Position"; Segmented { options: ["top", "bottom"]; current: win.o.barPosition; onPicked: v => win.o.barPosition = v } }
                    SettingRow { title: "Floating"; desc: "Detached rounded bar with margins."; Sw { checked: win.o.barFloating; onToggled: v => win.o.barFloating = v } }
                    SettingRow { title: "Auto-hide"; desc: "Slide away until the pointer touches the screen edge."; Sw { checked: win.o.barAutoHide; onToggled: v => win.o.barAutoHide = v } }
                    SettingRow { title: "Keep visible on empty workspace"; desc: "Do not auto-hide when there are no windows on the current workspace."; Sw { checked: win.o.barKeepOnEmpty; onToggled: v => win.o.barKeepOnEmpty = v } }
                    SettingRow { title: "Opacity"; desc: Math.round(win.o.barOpacity * 100) + "%"; Sl { value: win.o.barOpacity - 0.1; max: 0.9; onMoved: v => win.o.barOpacity = Math.round((v + 0.1) * 100) / 100 } }
                    SettingRow { title: "Height"; desc: win.o.barHeight + " px"; Sl { value: win.o.barHeight - 28; max: 24; onMoved: v => win.o.barHeight = Math.round(v) + 28 } }
                    SettingRow { title: "Scroll to change volume"; desc: "Scroll on empty bar space to adjust volume."; Sw { checked: win.o.barScrollVolume; onToggled: v => win.o.barScrollVolume = v } }
                    SettingRow { title: "Scroll volume step"; visible: win.o.barScrollVolume; desc: win.o.barScrollStep + "% when scrolling on empty bar space"; Sl { value: win.o.barScrollStep - 1; max: 19; onMoved: v => win.o.barScrollStep = Math.max(1, Math.round(v + 1)) } }
                    SettingRow { title: "Slider scroll step"; desc: win.o.sliderScrollStep + "% on scroll for Control Center volume & brightness, Volume Mixer, and Media Player volume"; Sl { value: win.o.sliderScrollStep - 1; max: 24; onMoved: v => win.o.sliderScrollStep = Math.max(1, Math.round(v + 1)) } }
                    SettingRow { title: "Media seek scroll step"; desc: win.o.mediaSeekStep + " s on scroll for Media Player seek slider"; Sl { value: win.o.mediaSeekStep - 1; max: 59; onMoved: v => win.o.mediaSeekStep = Math.max(1, Math.round(v + 1)) } }
                    SettingRow { title: "Right-click opens Control Center"; desc: "Open Control Center at cursor when right-clicking empty bar space."; Sw { checked: win.o.barRightClickCc; onToggled: v => win.o.barRightClickCc = v } }
                    SettingRow { title: "Monitors"; desc: "Show a bar on every monitor or only the first."; Segmented { options: [{ label: "All", value: "all" }, { label: "Primary", value: "primary" }]; current: win.o.barMonitors; onPicked: v => win.o.barMonitors = v } }
                    Section { text: "Modules" }
                    SettingRow { title: "Window title"; Sw { checked: win.o.barShowTitle; onToggled: v => win.o.barShowTitle = v } }
                    SettingRow { title: "Media"; Sw { checked: win.o.barShowMedia; onToggled: v => win.o.barShowMedia = v } }
                    SettingRow { title: "System tray"; Sw { checked: win.o.barShowTray; onToggled: v => win.o.barShowTray = v } }
                    SettingRow { title: "Keyboard layout"; Sw { checked: win.o.barShowLayout; onToggled: v => win.o.barShowLayout = v } }
                    SettingRow { title: "24-hour clock"; Sw { checked: win.o.barClock24h; onToggled: v => win.o.barClock24h = v } }
                    SettingRow { title: "Show seconds"; Sw { checked: win.o.barSeconds; onToggled: v => win.o.barSeconds = v } }
                }

                // ================= Dock =================
                Page {
                    id: dockPage
                    key: "dock"
                    property int pinDragFrom: -1
                    property int pinDragTarget: -1
                    property real pinDragOffsetY: 0
                    function movePinned(fromIdx, toIdx) {
                        const arr = win.o.dockPinned.slice();
                        if (fromIdx < 0 || toIdx < 0 || fromIdx >= arr.length || toIdx >= arr.length || fromIdx === toIdx) return;
                        const [moved] = arr.splice(fromIdx, 1);
                        arr.splice(toIdx, 0, moved);
                        win.o.dockPinned = arr;
                    }
                    Section { text: "Dock" }
                    SettingRow { title: "Enable dock"; Sw { checked: win.o.dockEnabled; onToggled: v => win.o.dockEnabled = v } }
                    SettingRow { title: "Floating"; desc: "Off = attached to the screen edge across the full width."; Sw { checked: win.o.dockFloating; onToggled: v => win.o.dockFloating = v } }
                    SettingRow { title: "Auto-hide"; Sw { checked: win.o.dockAutoHide; onToggled: v => win.o.dockAutoHide = v } }
                    SettingRow { title: "Keep visible on empty workspace"; desc: "Do not auto-hide when there are no windows on the current workspace."; Sw { checked: win.o.dockKeepOnEmpty; onToggled: v => win.o.dockKeepOnEmpty = v } }
                    SettingRow { title: "Opacity"; desc: Math.round(win.o.dockOpacity * 100) + "%"; Sl { value: win.o.dockOpacity - 0.1; max: 0.9; onMoved: v => win.o.dockOpacity = Math.round((v + 0.1) * 100) / 100 } }
                    SettingRow { title: "Icon size"; desc: win.o.dockIconSize + " px"; Sl { value: win.o.dockIconSize - 28; max: 44; onMoved: v => win.o.dockIconSize = Math.round(v) + 28 } }
                    SettingRow {
                        title: "Window preview anti-aliasing"
                        desc: "Supersampled mipmap smoothing on Dock & Workspace Switcher miniatures"
                        Sw { checked: win.o.previewAntialiasing; onToggled: v => win.o.previewAntialiasing = v }
                    }
                    SettingRow {
                        title: "Window preview blur"
                        desc: (win.o.previewBlur <= 0.005 ? (win.o.previewAntialiasing ? "Off (anti-aliased only)" : "Off") : Math.round(win.o.previewBlur * 100) + "%") + " · Softens Dock & Workspace Switcher miniatures"
                        Sl { value: win.o.previewBlur; max: 1.0; onMoved: v => win.o.previewBlur = Math.round(v * 100) / 100 }
                    }
                    SettingRow {
                        title: "Launcher button"
                        desc: "Show an application launcher button in the dock."
                        Sw {
                            checked: win.o.dockShowLauncher
                            onToggled: v => {
                                win.o.dockShowLauncher = v;
                                if (v && win.o.dockLauncherPosition === "pinned" && !win.o.dockPinned.includes("@launcher")) {
                                    win.o.dockPinned = ["@launcher"].concat(win.o.dockPinned);
                                } else if (!v && win.o.dockPinned.includes("@launcher")) {
                                    win.o.dockPinned = win.o.dockPinned.filter(p => p !== "@launcher");
                                }
                            }
                        }
                    }
                    SettingRow {
                        visible: win.o.dockShowLauncher
                        title: "Launcher position"
                        desc: win.o.dockLauncherPosition === "pinned"
                            ? "Placed in the pinned apps group (reorder below or drag on dock)"
                            : (win.o.dockLauncherPosition === "left" ? "Always fixed at the far left of the dock" : "Always fixed at the far right of the dock")
                        Segmented {
                            options: [
                                { label: "Always left", value: "left" },
                                { label: "In pinned", value: "pinned" },
                                { label: "Always right", value: "right" }
                            ]
                            current: win.o.dockLauncherPosition
                            onPicked: v => {
                                win.o.dockLauncherPosition = v;
                                if (v === "pinned" && win.o.dockShowLauncher && !win.o.dockPinned.includes("@launcher")) {
                                    win.o.dockPinned = ["@launcher"].concat(win.o.dockPinned);
                                } else if (v !== "pinned" && win.o.dockPinned.includes("@launcher")) {
                                    win.o.dockPinned = win.o.dockPinned.filter(p => p !== "@launcher");
                                }
                            }
                        }
                    }
                    SettingRow {
                        title: "App ordering"
                        desc: win.o.dockOrder === "pinned"
                            ? "1. Pinned apps  2. Other open apps by opening order (drag any app within its group)"
                            : "1. Open apps by workspace position  2. Closed pinned apps (drag closed pinned apps)"
                        Segmented {
                            options: [
                                { label: "Workspace", value: "workspace" },
                                { label: "Pinned first", value: "pinned" }
                            ]
                            current: win.o.dockOrder
                            onPicked: v => win.o.dockOrder = v
                        }
                    }
                    Section { text: "Pinned apps (drag or use arrows to reorder)" }
                    Repeater {
                        model: win.visible && dockPage.visible ? win.o.dockPinned : []
                        delegate: Rectangle {
                            id: pinRow
                            required property var modelData
                            required property int index
                            readonly property bool isLauncher: modelData === "@launcher"
                            readonly property var entry: isLauncher ? null : Apps.lookup(modelData)
                            readonly property bool isBeingDragged: dockPage.pinDragFrom === index
                            readonly property real stepH: 52
                            readonly property real shiftY: {
                                if (dockPage.pinDragFrom < 0 || isBeingDragged) return 0;
                                if (dockPage.pinDragFrom < dockPage.pinDragTarget && index > dockPage.pinDragFrom && index <= dockPage.pinDragTarget) return -stepH;
                                if (dockPage.pinDragFrom > dockPage.pinDragTarget && index >= dockPage.pinDragTarget && index < dockPage.pinDragFrom) return stepH;
                                return 0;
                            }
                            Layout.fillWidth: true
                            height: 52
                            z: isBeingDragged ? 10 : 1
                            radius: Theme.radiusS + 2
                            color: isBeingDragged ? Theme.surface2 : "transparent"
                            border.width: isBeingDragged ? 1 : 0
                            border.color: Theme.accent
                            transform: Translate {
                                y: pinRow.isBeingDragged ? dockPage.pinDragOffsetY : pinRow.shiftY
                                Behavior on y { enabled: !pinRow.isBeingDragged; NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                            }

                            RowLayout {
                                anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                                spacing: 10
                                Icon {
                                    text: "\uf0c9"
                                    font.pixelSize: 13
                                    tint: dragMa.containsMouse || pinRow.isBeingDragged ? Theme.accent : Theme.subtext
                                }
                                Image {
                                    visible: !pinRow.isLauncher
                                    width: 28; height: 28
                                    sourceSize: Qt.size(56, 56)
                                    source: pinRow.isLauncher ? "" : Apps.iconFor(pinRow.entry?.icon ?? pinRow.modelData)
                                }
                                Rectangle {
                                    visible: pinRow.isLauncher
                                    width: 28; height: 28; radius: 7
                                    color: Theme.surface3
                                    border.width: 1; border.color: Theme.border
                                    Icon {
                                        anchors.centerIn: parent
                                        text: "\uf00a"
                                        font.pixelSize: 13
                                        tint: Theme.accent
                                    }
                                }
                                Column {
                                    Layout.fillWidth: true
                                    Label { text: pinRow.isLauncher ? "App Launcher" : (pinRow.entry ? pinRow.entry.name : pinRow.modelData); font.weight: Font.Medium }
                                    Label { text: pinRow.isLauncher ? "Built-in launcher button" : pinRow.modelData; color: Theme.subtext; font.pixelSize: Theme.fsS }
                                }
                                IconButton {
                                    glyph: "\uf077"
                                    size: 28; iconSize: 11
                                    opacity: pinRow.index > 0 ? 1 : 0.35
                                    onClicked: if (pinRow.index > 0) dockPage.movePinned(pinRow.index, pinRow.index - 1)
                                }
                                IconButton {
                                    glyph: "\uf078"
                                    size: 28; iconSize: 11
                                    opacity: pinRow.index < win.o.dockPinned.length - 1 ? 1 : 0.35
                                    onClicked: if (pinRow.index < win.o.dockPinned.length - 1) dockPage.movePinned(pinRow.index, pinRow.index + 1)
                                }
                                Button {
                                    text: "Remove"
                                    danger: true
                                    onClicked: {
                                        if (pinRow.isLauncher) win.o.dockShowLauncher = false;
                                        win.o.dockPinned = win.o.dockPinned.filter(p => p !== pinRow.modelData);
                                    }
                                }
                            }

                            MouseArea {
                                id: dragMa
                                anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: parent.right; rightMargin: 165 }
                                hoverEnabled: true
                                cursorShape: pinRow.isBeingDragged ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                property real pressY: 0
                                property bool dragging: false
                                onPressed: m => {
                                    pressY = m.y;
                                    dragging = false;
                                    dockPage.interactive = false;
                                }
                                onPositionChanged: m => {
                                    if (!pressed) return;
                                    const dy = m.y - pressY + (pinRow.isBeingDragged ? dockPage.pinDragOffsetY : 0);
                                    if (!dragging && Math.abs(dy) > 4) {
                                        dragging = true;
                                        dockPage.pinDragFrom = pinRow.index;
                                        dockPage.pinDragTarget = pinRow.index;
                                    }
                                    if (dragging && dockPage.pinDragFrom === pinRow.index) {
                                        const count = win.o.dockPinned.length;
                                        const minDy = -pinRow.index * pinRow.stepH;
                                        const maxDy = (count - 1 - pinRow.index) * pinRow.stepH;
                                        const clampedDy = Math.max(minDy, Math.min(maxDy, dy));
                                        dockPage.pinDragOffsetY = clampedDy;
                                        const slotOffset = Math.round(clampedDy / pinRow.stepH);
                                        dockPage.pinDragTarget = Math.max(0, Math.min(count - 1, pinRow.index + slotOffset));
                                    }
                                }
                                onReleased: {
                                    dockPage.interactive = true;
                                    if (dragging && dockPage.pinDragFrom === pinRow.index) {
                                        const from = dockPage.pinDragFrom;
                                        const to = dockPage.pinDragTarget;
                                        dockPage.pinDragFrom = -1;
                                        dockPage.pinDragTarget = -1;
                                        dockPage.pinDragOffsetY = 0;
                                        dockPage.movePinned(from, to);
                                    }
                                    dragging = false;
                                }
                                onCanceled: {
                                    dockPage.interactive = true;
                                    dockPage.pinDragFrom = -1;
                                    dockPage.pinDragTarget = -1;
                                    dockPage.pinDragOffsetY = 0;
                                    dragging = false;
                                }
                            }
                            Rectangle {
                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                height: 1
                                color: Theme.border
                                visible: !pinRow.isBeingDragged
                            }
                        }
                    }
                    SettingRow { title: "Pin an app"; desc: "Desktop file id, e.g. org.kde.konsole"
                        TextField { id: pinId; width: 220; placeholder: "app id"; onAccepted: { if (text) { win.o.dockPinned = win.o.dockPinned.concat([text]); text = ""; } } }
                        Button { text: "Add"; primary: true; onClicked: { if (pinId.text) { win.o.dockPinned = win.o.dockPinned.concat([pinId.text]); pinId.text = ""; } } } }
                    Label { Layout.topMargin: 8; text: "Tip: right-click any dock icon to pin or unpin it, or drag icons directly on the dock."; color: Theme.subtext; font.pixelSize: Theme.fsS + 1 }
                }

                // ================= Widgets =================
                Page {
                    id: widgetsPage
                    key: "widgets"
                    Section { text: "Desktop widgets & editor" }
                    SettingRow {
                        title: "Interactive Widget Editor"
                        desc: "Add, move, resize, recolor, and configure Digital/Analog Clocks, Weather, System Monitor, Media Player, Audio Visualizer, Audio Mixer, Calendar, and Command Buttons."
                        Button {
                            text: "Open Desktop Widget Editor"
                            glyph: "\uf009"
                            primary: true
                            onClicked: Panels.open("widgeteditor")
                        }
                    }
                    SettingRow { title: "Enable desktop widgets"; Sw { checked: win.o.widgetsEnabled; onToggled: v => win.o.widgetsEnabled = v } }
                    SettingRow { title: "Default card opacity"; desc: Math.round(win.o.widgetsOpacity * 100) + "%"; Sl { value: win.o.widgetsOpacity - 0.1; max: 0.9; onMoved: v => win.o.widgetsOpacity = Math.round((v + 0.1) * 100) / 100 } }

                    Section { text: "Widget presets (" + WidgetPresets.presetList.length + ")" }
                    SettingRow {
                        title: "Current wallpaper preset"
                        desc: (WidgetPresets.wallpaperMap && WidgetPresets.wallpaperMap[Wallpaper.current])
                            ? ("Assigned to " + Wallpaper.current.split("/").pop())
                            : "No preset assigned to current wallpaper — using Default preset"
                        Flow {
                            width: 390; spacing: 6
                            Repeater {
                                model: win.visible && widgetsPage.visible ? WidgetPresets.presetList : []
                                delegate: Chip {
                                    required property var modelData
                                    text: modelData.id === "default" ? "Default (Fallback)" : modelData.name
                                    active: WidgetPresets.presetForWallpaper(Wallpaper.current) === modelData.id
                                    onClicked: WidgetPresets.assignPresetToWallpaper(Wallpaper.current, modelData.id)
                                }
                            }
                        }
                    }
                    Repeater {
                        model: win.visible && widgetsPage.visible ? WidgetPresets.presetList : []
                        delegate: SettingRow {
                            required property var modelData
                            title: modelData.name + (modelData.id === "default" ? " (Default fallback)" : "")
                            desc: (modelData.widgets?.length ?? 0) + " widgets"
                            Button {
                                text: "Edit in Canvas"
                                glyph: "\uf044"
                                primary: WidgetPresets.activePresetId === modelData.id
                                onClicked: {
                                    WidgetPresets.editingPresetId = modelData.id;
                                    Panels.open("widgeteditor");
                                }
                            }
                            Button {
                                visible: modelData.id === "default"
                                text: "Reset"
                                glyph: "\uf021"
                                onClicked: WidgetPresets.resetDefaultPreset()
                            }
                            Button {
                                visible: modelData.id !== "default"
                                text: "Delete"
                                danger: true
                                onClicked: WidgetPresets.deletePreset(modelData.id)
                            }
                        }
                    }
                    SettingRow {
                        title: "Create new preset"
                        desc: "Clones the currently active preset so you can customize it."
                        TextField {
                            id: settingsPresetName
                            width: 220
                            placeholder: "Preset name…"
                            onAccepted: {
                                if (text.trim()) {
                                    WidgetPresets.createPreset(text, WidgetPresets.activePresetId);
                                    text = "";
                                }
                            }
                        }
                        Button {
                            text: "Create"
                            glyph: "\uf067"
                            primary: true
                            onClicked: {
                                WidgetPresets.createPreset(settingsPresetName.text, WidgetPresets.activePresetId);
                                settingsPresetName.text = "";
                            }
                        }
                    }

                    Section { text: "Per-wallpaper preset assignments" }
                    Repeater {
                        model: win.visible && widgetsPage.visible ? Wallpaper.files : []
                        delegate: SettingRow {
                            id: wpAssignRow
                            required property string modelData
                            readonly property string pid: {
                                const _ = WidgetPresets.revision;
                                return WidgetPresets.presetForWallpaper(modelData);
                            }
                            title: modelData.split("/").pop() + (modelData === Wallpaper.current ? " (Current)" : "")
                            desc: (WidgetPresets.wallpaperMap && WidgetPresets.wallpaperMap[modelData])
                                ? ("Assigned preset: " + (WidgetPresets.presets[pid]?.name ?? "Default"))
                                : "Using Default preset"
                            Flow {
                                width: 340; spacing: 5
                                Repeater {
                                    model: WidgetPresets.presetList
                                    delegate: Chip {
                                        required property var modelData
                                        implicitHeight: 26
                                        text: modelData.id === "default" ? "Default" : modelData.name
                                        active: wpAssignRow.pid === modelData.id
                                        onClicked: WidgetPresets.assignPresetToWallpaper(wpAssignRow.modelData, modelData.id)
                                    }
                                }
                            }
                        }
                    }

                    Section { text: "Media player widget options" }
                    SettingRow {
                        title: "Override scroll steps"
                        desc: "Use custom volume and seek scroll steps for desktop Media Player widgets."
                        Sw { checked: win.o.widgetMediaOverrideScroll; onToggled: v => win.o.widgetMediaOverrideScroll = v }
                    }
                    SettingRow {
                        visible: win.o.widgetMediaOverrideScroll
                        title: "Widget volume scroll step"
                        desc: win.o.widgetMediaVolumeStep + "% when scrolling on the desktop widget Media Player volume slider"
                        Sl { value: win.o.widgetMediaVolumeStep - 1; max: 24; onMoved: v => win.o.widgetMediaVolumeStep = Math.max(1, Math.round(v + 1)) }
                    }
                    SettingRow {
                        visible: win.o.widgetMediaOverrideScroll
                        title: "Widget seek scroll step"
                        desc: win.o.widgetMediaSeekStep + " s when scrolling on the desktop widget Media Player seek slider"
                        Sl { value: win.o.widgetMediaSeekStep - 1; max: 59; onMoved: v => win.o.widgetMediaSeekStep = Math.max(1, Math.round(v + 1)) }
                    }

                    Section { text: "Weather widget options" }
                    SettingRow { title: "City"; desc: "Leave empty to detect automatically."; TextField { width: 220; text: win.o.weatherCity; onAccepted: win.o.weatherCity = text } }
                    SettingRow { title: "Fahrenheit"; Sw { checked: win.o.weatherFahrenheit; onToggled: v => win.o.weatherFahrenheit = v } }
                }

                // ================= Notifications & OSD =================
                Page {
                    key: "notifs"
                    Section { text: "Notifications" }
                    SettingRow { title: "Do not disturb"; desc: "Collect notifications silently in the history."; Sw { checked: win.o.dnd; onToggled: v => win.o.dnd = v } }
                    SettingRow { title: "Popup duration"; desc: (win.o.notifTimeout / 1000).toFixed(0) + " s"; Sl { value: win.o.notifTimeout - 1000; max: 14000; onMoved: v => win.o.notifTimeout = Math.round((v + 1000) / 500) * 500 } }
                    SettingRow { title: "Position"; Row { spacing: 6
                        Repeater { model: ["top-right", "top-left", "bottom-right", "bottom-left"]
                            delegate: Chip { required property var modelData; text: modelData; active: win.o.notifPosition === modelData; onClicked: win.o.notifPosition = modelData } } } }
                    Section { text: "On-screen display" }
                    SettingRow { title: "Enable OSD"; desc: "Master switch for all on-screen display popups."; Sw { checked: win.o.osdEnabled; onToggled: v => win.o.osdEnabled = v } }
                    SettingRow { title: "OSD duration"; desc: win.o.osdTimeout + " ms"; Sl { value: win.o.osdTimeout - 600; max: 3400; onMoved: v => win.o.osdTimeout = Math.round((v + 600) / 100) * 100 } }
                    Section { text: "OSD categories" }
                    SettingRow { title: "Volume"; desc: "Speaker volume changes and mute state."; Sw { checked: win.o.osdVolume; onToggled: v => win.o.osdVolume = v } }
                    SettingRow { title: "Microphone"; desc: "Microphone mute/unmute state."; Sw { checked: win.o.osdMic; onToggled: v => win.o.osdMic = v } }
                    SettingRow { title: "Brightness"; desc: "Screen backlight changes."; Sw { checked: win.o.osdBrightness; onToggled: v => win.o.osdBrightness = v } }
                    SettingRow { title: "Media playback"; desc: "Track changes and play/pause."; Sw { checked: win.o.osdMedia; onToggled: v => win.o.osdMedia = v } }
                    SettingRow { title: "Keyboard layout"; desc: "Active keyboard layout switches."; Sw { checked: win.o.osdLayout; onToggled: v => win.o.osdLayout = v } }
                    SettingRow { title: "Lock keys"; desc: "Caps Lock, Num Lock, and Scroll Lock indicators."; Sw { checked: win.o.osdLockKeys; onToggled: v => win.o.osdLockKeys = v } }
                    SettingRow { title: "Do Not Disturb"; desc: "Do Not Disturb toggle notifications."; Sw { checked: win.o.osdDnd; onToggled: v => win.o.osdDnd = v } }
                }

                // ================= Keybindings =================
                Page {
                    id: keysPage
                    key: "keys"
                    property string searchQuery: ""
                    property string editingId: ""
                    property bool showNumberedWs: false

                    function beginCapture(id) {
                        editingId = "";
                        Keybinds.startCapture(id);
                        keyCatcher.forceActiveFocus();
                    }

                    Item {
                        id: keyCatcher
                        width: 0; height: 0
                        onActiveFocusChanged: {
                            if (!activeFocus && Keybinds.capturingId !== "")
                                Keybinds.stopCapture();
                        }
                        Keys.onPressed: ev => {
                            if (Keybinds.capturingId === "") return;
                            ev.accepted = true;
                            Keybinds.heldMods = ev.modifiers;
                            const spec = Keybinds.eventToSpec(ev);
                            if (spec === "__cancel__") {
                                Keybinds.stopCapture();
                                win.holder.forceActiveFocus();
                            } else if (spec !== null) {
                                const id = Keybinds.capturingId;
                                Keybinds.stopCapture();
                                Keybinds.set(id, spec);
                                win.holder.forceActiveFocus();
                            }
                        }
                        Keys.onReleased: ev => {
                            if (Keybinds.capturingId === "") return;
                            ev.accepted = true;
                            Keybinds.heldMods = ev.modifiers;
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.bottomMargin: 8
                        spacing: 8
                        TextField {
                            id: kbSearch
                            Layout.fillWidth: true
                            glyph: "\uf002"
                            placeholder: "Search actions or shortcuts…"
                            onEdited: keysPage.searchQuery = text.trim().toLowerCase()
                            input.Keys.onEscapePressed: ev => {
                                if (text !== "") {
                                    text = "";
                                    keysPage.searchQuery = "";
                                    ev.accepted = true;
                                }
                            }
                        }
                        Button {
                            text: keysPage.showNumberedWs ? "Hide 1–10" : "Workspaces 1–10"
                            glyph: "\uf009"
                            primary: keysPage.showNumberedWs
                            onClicked: keysPage.showNumberedWs = !keysPage.showNumberedWs
                        }
                        Button {
                            visible: Keybinds.modifiedCount > 0
                            text: "Reset all (" + Keybinds.modifiedCount + ")"
                            glyph: "\uf0e2"
                            danger: true
                            onClicked: {
                                Keybinds.stopCapture();
                                keysPage.editingId = "";
                                Keybinds.resetAll();
                            }
                        }
                    }

                    Label {
                        Layout.fillWidth: true
                        Layout.bottomMargin: 6
                        text: "Click a shortcut badge to record keys (or Mouse4/Mouse5), or use the pencil button to edit raw Hyprland syntax."
                        color: Theme.subtext
                        font.pixelSize: Theme.fsS + 1
                        wrapMode: Text.Wrap
                    }

                    Rectangle {
                        visible: Keybinds.lastError !== ""
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        Layout.bottomMargin: 6
                        implicitHeight: errRow.implicitHeight + 16
                        radius: Theme.radiusS + 2
                        color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.14)
                        border.width: 1
                        border.color: Theme.danger
                        RowLayout {
                            id: errRow
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 12 }
                            spacing: 10
                            Icon { text: "\uf071"; tint: Theme.danger; font.pixelSize: 14 }
                            Label {
                                Layout.fillWidth: true
                                text: Keybinds.lastError
                                color: Theme.danger
                                font.pixelSize: Theme.fsS + 1
                                wrapMode: Text.Wrap
                            }
                            IconButton { glyph: "\uf00d"; size: 26; iconSize: 11; onClicked: Keybinds.lastError = "" }
                        }
                    }

                    Repeater {
                        model: win.visible && keysPage.visible ? Keybinds.sections : []
                        delegate: ColumnLayout {
                            id: secBlock
                            required property string modelData
                            Layout.fillWidth: true
                            spacing: 0

                            readonly property var items: {
                                if (secBlock.modelData === "Numbered workspaces" && !keysPage.showNumberedWs && keysPage.searchQuery === "")
                                    return [];
                                const q = keysPage.searchQuery;
                                return Keybinds.defs.filter(d => {
                                    if (d.section !== secBlock.modelData) return false;
                                    if (!q) return true;
                                    const cur = Keybinds.get(d.id);
                                    return d.title.toLowerCase().includes(q)
                                        || cur.toLowerCase().includes(q)
                                        || Keybinds.pretty(cur).toLowerCase().includes(q)
                                        || d.id.toLowerCase().includes(q);
                                });
                            }

                            visible: items.length > 0

                            Section { text: secBlock.modelData }

                            Repeater {
                                model: secBlock.items
                                delegate: SettingRow {
                                    id: kbRow
                                    required property var modelData
                                    readonly property string kbId: modelData.id
                                    readonly property string curSpec: Keybinds.get(kbId)
                                    readonly property bool isMod: Keybinds.isModified(kbId)
                                    readonly property bool isCapturing: Keybinds.capturingId === kbId
                                    readonly property bool isEditing: keysPage.editingId === kbId
                                    readonly property var conflicts: Keybinds.conflictsFor(kbId)

                                    title: modelData.title
                                    desc: conflicts.length > 0
                                        ? ("Conflict: also bound to " + conflicts.join(", "))
                                        : (isMod ? ("Default: " + Keybinds.pretty(modelData.def)) : "")

                                    Row {
                                        visible: kbRow.isEditing
                                        spacing: 6
                                        TextField {
                                            id: rawField
                                            width: 220
                                            height: 32
                                            placeholder: "e.g. SUPER + SHIFT + S"
                                            onAccepted: {
                                                if (Keybinds.set(kbRow.kbId, text)) {
                                                    keysPage.editingId = "";
                                                    win.holder.forceActiveFocus();
                                                }
                                            }
                                            input.Keys.onEscapePressed: ev => {
                                                keysPage.editingId = "";
                                                win.holder.forceActiveFocus();
                                                ev.accepted = true;
                                            }
                                            Connections {
                                                target: keysPage
                                                function onEditingIdChanged() {
                                                    if (keysPage.editingId === kbRow.kbId) {
                                                        rawField.text = kbRow.curSpec;
                                                        rawField.forceActiveFocus();
                                                        rawField.input.selectAll();
                                                    }
                                                }
                                            }
                                        }
                                        IconButton {
                                            glyph: "\uf00c"
                                            size: 30; iconSize: 12
                                            active: true
                                            onClicked: {
                                                if (Keybinds.set(kbRow.kbId, rawField.text)) {
                                                    keysPage.editingId = "";
                                                    win.holder.forceActiveFocus();
                                                }
                                            }
                                        }
                                        IconButton {
                                            glyph: "\uf00d"
                                            size: 30; iconSize: 12
                                            baseColor: Theme.surface2
                                            onClicked: {
                                                keysPage.editingId = "";
                                                win.holder.forceActiveFocus();
                                            }
                                        }
                                    }

                                    Row {
                                        visible: !kbRow.isEditing
                                        spacing: 6
                                        Rectangle {
                                            height: 30
                                            width: Math.max(96, pillLabel.implicitWidth + 24)
                                            radius: 8
                                            color: kbRow.isCapturing
                                                ? Theme.accent
                                                : (pillMa.containsMouse ? Theme.hover : (kbRow.isMod ? Theme.accentDim : Theme.surface3))
                                            border.width: kbRow.conflicts.length > 0 || kbRow.isMod || kbRow.isCapturing ? 1 : 0
                                            border.color: kbRow.conflicts.length > 0
                                                ? Theme.danger
                                                : (kbRow.isCapturing || kbRow.isMod ? Theme.accent : "transparent")
                                            Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                            Label {
                                                id: pillLabel
                                                anchors.centerIn: parent
                                                text: kbRow.isCapturing
                                                    ? Keybinds.modsPreview(Keybinds.heldMods)
                                                    : Keybinds.pretty(kbRow.curSpec)
                                                font.family: kbRow.isCapturing ? Theme.font : "monospace"
                                                font.pixelSize: Theme.fsS + 1
                                                font.weight: kbRow.isCapturing || kbRow.isMod ? Font.DemiBold : Font.Normal
                                                color: kbRow.isCapturing
                                                    ? Theme.onAccent
                                                    : (kbRow.curSpec === "" ? Theme.subtext : Theme.text)
                                            }

                                            MouseArea {
                                                id: pillMa
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.BackButton | Qt.ForwardButton
                                                onClicked: m => {
                                                    if (kbRow.isCapturing) {
                                                        if (m.button === Qt.BackButton) {
                                                            Keybinds.stopCapture();
                                                            Keybinds.set(kbRow.kbId, "mouse:275");
                                                            win.holder.forceActiveFocus();
                                                        } else if (m.button === Qt.ForwardButton) {
                                                            Keybinds.stopCapture();
                                                            Keybinds.set(kbRow.kbId, "mouse:276");
                                                            win.holder.forceActiveFocus();
                                                        } else if (m.button === Qt.MiddleButton) {
                                                            Keybinds.stopCapture();
                                                            Keybinds.set(kbRow.kbId, "mouse:274");
                                                            win.holder.forceActiveFocus();
                                                        } else {
                                                            Keybinds.stopCapture();
                                                            win.holder.forceActiveFocus();
                                                        }
                                                    } else if (m.button === Qt.LeftButton) {
                                                        keysPage.beginCapture(kbRow.kbId);
                                                    }
                                                }
                                            }
                                        }
                                        IconButton {
                                            glyph: "\uf044"
                                            size: 30; iconSize: 12
                                            baseColor: Theme.surface2
                                            onClicked: {
                                                Keybinds.stopCapture();
                                                keysPage.editingId = kbRow.kbId;
                                            }
                                        }
                                        IconButton {
                                            visible: kbRow.curSpec !== ""
                                            glyph: "\uf05e"
                                            size: 30; iconSize: 12
                                            baseColor: Theme.surface2
                                            onClicked: {
                                                Keybinds.stopCapture();
                                                Keybinds.disable(kbRow.kbId);
                                            }
                                        }
                                        IconButton {
                                            visible: kbRow.isMod
                                            glyph: "\uf0e2"
                                            size: 30; iconSize: 12
                                            baseColor: Theme.surface2
                                            onClicked: {
                                                Keybinds.stopCapture();
                                                Keybinds.reset(kbRow.kbId);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ================= System =================
                Page {
                    key: "system"
                    Section { text: "Sliders & media" }
                    SettingRow { title: "Slider scroll step"; desc: win.o.sliderScrollStep + "% on scroll for Control Center volume & brightness, Volume Mixer, and Media Player volume"; Sl { value: win.o.sliderScrollStep - 1; max: 24; onMoved: v => win.o.sliderScrollStep = Math.max(1, Math.round(v + 1)) } }
                    SettingRow { title: "Media seek scroll step"; desc: win.o.mediaSeekStep + " s on scroll for Media Player seek slider"; Sl { value: win.o.mediaSeekStep - 1; max: 59; onMoved: v => win.o.mediaSeekStep = Math.max(1, Math.round(v + 1)) } }
                    Section { text: "Default apps" }
                    SettingRow { title: "Terminal"; TextField { width: 200; text: win.o.terminal; onAccepted: win.o.terminal = text } }
                    SettingRow { title: "Browser"; TextField { width: 200; text: win.o.browser; onAccepted: win.o.browser = text } }
                    SettingRow { title: "File manager"; TextField { width: 200; text: win.o.fileManager; onAccepted: win.o.fileManager = text } }
                    SettingRow { title: "Web search URL"; desc: "Used by the launcher (https:// or http://)."; TextField { width: 260; text: win.o.webSearchUrl; onAccepted: { if (/^https?:\/\//i.test(text.trim())) win.o.webSearchUrl = text.trim(); } } }
                    Section { text: "Security" }
                    SettingRow { title: "Lock on suspend"; desc: "Automatically lock the screen before suspending or hibernating."
                        Sw { checked: win.o.lockOnSuspend; onToggled: v => win.o.lockOnSuspend = v } }
                    Section { text: "Utilities" }
                    SettingRow { title: "Screen recorder"; desc: Recorder.tool ? "Using " + Recorder.tool : "None found. Install wf-recorder (sudo pacman -S wf-recorder)." }
                    SettingRow { title: "Backlight"; desc: Brightness.available ? Brightness.device : "No controllable backlight detected." }
                    Section { text: "Shell" }
                    SettingRow { title: "Reload shell"; desc: "Restarts the shell process."
                        Button { text: "Reload"; glyph: "\uf021"; onClicked: Quickshell.reload(true) } }
                    SettingRow { title: "Config file"; desc: Config.dir + "/config.json" }
                }
            }
        }
    }
}
