import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import QtQuick
import qs.config
import qs.components
import qs.services

// Frozen-frame screenshot tool: drag to select a region, Enter/release to capture, Esc to cancel.
Variants {
    model: Quickshell.screens

    PanelWindow {
        id: win
        required property var modelData
        screen: modelData
        visible: Screenshot.active && Screenshot.screenName === modelData.name
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "hyprshell-screenshot"
        WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        property real sx: 0
        property real sy: 0
        property real ex: 0
        property real ey: 0
        property bool selecting: false
        readonly property real rx: Math.min(sx, ex)
        readonly property real ry: Math.min(sy, ey)
        readonly property real rw: Math.abs(ex - sx)
        readonly property real rh: Math.abs(ey - sy)
        property string outFile: ""

        function capture(region) {
            const dir = Config.home + "/Pictures/Screenshots";
            const outFile = Screenshot.mode === "debug" ? (Screenshot.runtimeDir + "/hs-debug.png") : (dir + "/screenshot-" + Screenshot.stamp() + ".png");
            const k = view.implicitWidth > 0 && view.width > 0 ? (view.implicitWidth / view.width) : 1;
            const cw = Math.max(1, Math.round(win.rw * k));
            const ch = Math.max(1, Math.round(win.rh * k));
            const cx = Math.max(0, Math.round(win.rx * k));
            const cy = Math.max(0, Math.round(win.ry * k));
            const cropSpec = cw + "x" + ch + "+" + cx + "+" + cy;
            const mode = Screenshot.mode;
            Screenshot.cancel();
            Quickshell.execDetached([
                "sh", "-c",
                "umask 077 && mkdir -p -- \"$1\" && [ ! -L \"$3\" ] && " +
                "if [ \"$5\" = \"1\" ]; then magick -- \"png:$2\" -crop \"$6\" +repage \"png:$3\"; else cp -- \"$2\" \"$3\"; fi && " +
                "if [ \"$4\" != \"debug\" ]; then wl-copy --type image/png < \"$3\" && notify-send -a Screenshot -i \"$3\" 'Screenshot saved' \"$3\"; fi",
                "sh", dir, Screenshot.freezeFile, outFile, mode, region ? "1" : "0", cropSpec
            ]);
        }

        onVisibleChanged: {
            if (!visible) return;
            selecting = false; sx = sy = ex = ey = 0;
        }

        FocusScope {
            anchors.fill: parent
            focus: win.visible
            Keys.onEscapePressed: Screenshot.cancel()
            Keys.onReturnPressed: if (win.rw > 4) win.capture(true)

            Image {
                id: view
                anchors.fill: parent
                source: win.visible ? ("file://" + Screenshot.freezeFile + "?v=" + Screenshot.freezeId) : ""
                cache: false
                asynchronous: false
                fillMode: Image.Stretch
            }
            // dim everything outside the selection
            Rectangle { x: 0; y: 0; width: parent.width; height: win.selecting ? win.ry : parent.height; color: "#99000000" }
            Rectangle { x: 0; y: win.ry + win.rh; width: parent.width; height: win.selecting ? parent.height - win.ry - win.rh : 0; color: "#99000000" }
            Rectangle { x: 0; y: win.ry; width: win.rx; height: win.rh; color: "#99000000" }
            Rectangle { x: win.rx + win.rw; y: win.ry; width: win.selecting ? parent.width - win.rx - win.rw : 0; height: win.rh; color: "#99000000" }
            Rectangle {
                visible: win.selecting
                x: win.rx; y: win.ry; width: win.rw; height: win.rh
                color: "transparent"; border.width: 2; border.color: Theme.accent
            }
            Label {
                visible: win.selecting && win.rw > 0
                x: win.rx; y: Math.max(0, win.ry - 24)
                text: Math.round(win.rw) + " × " + Math.round(win.rh)
                color: "white"
            }
            Label {
                visible: !win.selecting && Screenshot.mode === "region"
                anchors.centerIn: parent
                text: "Drag to select an area  ·  Esc to cancel"
                color: "white"
                font.pixelSize: Theme.fsL
            }
            MouseArea {
                anchors.fill: parent
                enabled: Screenshot.mode === "region"
                cursorShape: Qt.CrossCursor
                onPressed: m => { win.sx = win.ex = m.x; win.sy = win.ey = m.y; win.selecting = true; }
                onPositionChanged: m => { if (pressed) { win.ex = m.x; win.ey = m.y; } }
                onReleased: if (win.rw > 4 && win.rh > 4) win.capture(true); else win.selecting = false
            }
        }
    }
}
