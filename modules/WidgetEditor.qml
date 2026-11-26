import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import qs.config
import qs.components
import qs.services

// Interactive full-screen Desktop Widget Editor:
// - Create, edit, rename, reset, and delete widget presets
// - Assign any preset & custom accent color to any wallpaper
// - Reorder widget layers (front/forward/backward/back & drag-to-reorder)
// - Add, select, drag-move, drag-resize, rotate, duplicate, delete, undo/redo, and customize all 11 widget types
Variants {
    model: Quickshell.screens.slice(0, 1)

    PanelWindow {
        id: win
        required property var modelData
        screen: modelData
        readonly property string name: "widgeteditor"
        readonly property string targetScreenName: modelData ? modelData.name : (screen ? screen.name : "")
        readonly property bool open: Panels.active === name && (Panels.screenName === targetScreenName || Panels.screenName === "")

        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        visible: (open || closing.running) && !imagePickerProc.running
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "hyprshell-widgeteditor"
        WlrLayershell.keyboardFocus: (open && !imagePickerProc.running) ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        property string activeTab: "properties" // "properties" | "add" | "presets"
        property bool inspectorVisible: true
        property bool shortcutsOpen: false

        // Live drag/resize/rotate state for the selected widget
        property bool gizmoDragging: false
        property bool gizmoResizing: false
        property bool gizmoRotating: false
        property real liveX: 40
        property real liveY: 60
        property real liveW: 300
        property real liveH: 150
        property real liveRot: 0

        // Drag-to-reorder state for the Layers list (displayIdx 0 = topmost layer)
        property int layerDragFrom: -1
        property int layerDragTarget: -1
        property real layerDragOffsetY: 0

        Component.onCompleted: {
            if (screen && screen.name === Quickshell.screens[0].name)
                Panels.registry[name] = win;
        }
        Timer { id: closing; interval: Theme.animSlow + 60 }

        onOpenChanged: {
            if (open) {
                inspectorVisible = true;
                shortcutsOpen = false;
                gizmoDragging = false;
                gizmoResizing = false;
                gizmoRotating = false;
                layerDragFrom = -1;
                layerDragTarget = -1;
                layerDragOffsetY = 0;
                Wallpaper.refresh();
                WidgetPresets.editingPresetId = WidgetPresets.activePresetId;
                const list = WidgetPresets.editingWidgets;
                if (list.length > 0 && !WidgetPresets.selectedWidget)
                    WidgetPresets.selectedWidgetId = list[list.length - 1].id;
                Qt.callLater(() => canvasFocusTarget.forceActiveFocus());
            } else {
                WidgetPresets.save();
                if (Panels.instantClose) closing.stop();
                else closing.restart();
            }
        }

        readonly property var selWidget: WidgetPresets.selectedWidget
        readonly property int selLayerIndex: {
            const _ = WidgetPresets.revision;
            if (!win.selWidget) return -1;
            return WidgetPresets.editingWidgets.findIndex(w => w && w.id === win.selWidget.id);
        }

        onSelWidgetChanged: {
            if (!gizmoDragging && !gizmoResizing && !gizmoRotating && selWidget) {
                liveX = selWidget.x ?? 40;
                liveY = selWidget.y ?? 60;
                liveW = selWidget.width ?? 300;
                liveH = selWidget.height ?? 150;
                liveRot = selWidget.rotation ?? 0;
            }
        }

        function focusCanvas() {
            canvasFocusTarget.forceActiveFocus();
        }

        function patchSelected(patch, coalesceKey) {
            if (!win.selWidget) return;
            WidgetPresets.updateWidget(win.selWidget.id, patch, coalesceKey);
        }

        function formatAngle(deg) {
            const r = Math.round((Number(deg) || 0) * 100) / 100;
            return String(Number(r.toFixed(2)));
        }

        function wrapAngle(deg) {
            let d = Number(deg) || 0;
            while (d > 180) d -= 360;
            while (d < -180) d += 360;
            return WidgetPresets.snapToGrid ? Math.round(d) : (Math.round(d * 100) / 100);
        }

        function widgetSummary(w) {
            if (!w) return "";
            if (w.name && String(w.name).trim() !== "") return String(w.name).trim();
            const meta = win.typeMeta(w.type);
            if (w.type === "button" && w.label) return w.label;
            if (w.type === "label" && w.text) return w.text.slice(0, 22);
            if (w.type === "image" && w.imagePath) return w.imagePath.split("/").pop().slice(0, 22) || meta.label;
            return meta.label;
        }

        function focusWidgetRename() {
            if (!win.selWidget) return;
            win.inspectorVisible = true;
            win.activeTab = "properties";
            Qt.callLater(() => {
                widgetNameField.forceActiveFocus();
                widgetNameField.input.selectAll();
            });
        }

        function openImageFilePicker() {
            if (imagePickerProc.running || !win.selWidget) return;
            imagePickerProc.targetWidgetId = win.selWidget.id;
            let curPath = (win.selWidget.imagePath || "").trim();
            if (curPath.startsWith("file://")) curPath = curPath.slice(7);
            else if (curPath.startsWith("~/")) curPath = Config.home + curPath.slice(1);
            let startDir = Config.home + "/Pictures";
            if (curPath.startsWith("/") && curPath.lastIndexOf("/") > 0) {
                startDir = curPath.substring(0, curPath.lastIndexOf("/"));
            }
            imagePickerProc.command = [
                "sh", "-c",
                "dir=\"$1\"; [ -d \"$dir\" ] || dir=\"$HOME/Pictures\"; [ -d \"$dir\" ] || dir=\"$HOME\"; " +
                "if command -v kdialog >/dev/null 2>&1; then " +
                "  exec kdialog --title 'Select Image' --getopenfilename \"$dir\" 'Image Files (*.png *.jpg *.jpeg *.webp *.gif *.bmp *.svg)'; " +
                "elif command -v zenity >/dev/null 2>&1; then " +
                "  exec zenity --title='Select Image' --file-selection --filename=\"$dir/\" --file-filter='Images | *.png *.jpg *.jpeg *.webp *.gif *.bmp *.svg'; " +
                "elif command -v yad >/dev/null 2>&1; then " +
                "  exec yad --title='Select Image' --file --filename=\"$dir/\"; " +
                "fi; exit 1",
                "sh", startDir
            ];
            imagePickerProc.running = true;
        }

        Process {
            id: imagePickerProc
            property string targetWidgetId: ""
            stdout: StdioCollector {
                onStreamFinished: {
                    const chosen = text.trim().split("\n")[0].trim();
                    if (chosen && imagePickerProc.targetWidgetId) {
                        WidgetPresets.updateWidget(imagePickerProc.targetWidgetId, { imagePath: chosen }, "");
                    }
                }
            }
            onExited: {
                imagePickerProc.targetWidgetId = "";
                if (win.open) Qt.callLater(() => canvasFocusTarget.forceActiveFocus());
            }
        }

        function typeMeta(t) {
            return WidgetPresets.widgetTypes.find(x => x.type === t) ?? { type: t, label: t, glyph: "\uf009", desc: "" };
        }

        // Editable numeric stepper input (supports int or float typing, Enter/blur commit, Up/Down arrows, and -/+ buttons)
        component NumStepperField: RowLayout {
            id: nf
            property string prefix: ""
            property string suffix: "px"
            property bool allowFloat: false
            property real value: 0
            property real minVal: 0
            property real maxVal: 9999
            property real step: 10
            property real fineStep: allowFloat ? 0.1 : 1
            signal committed(real newValue)

            function normVal(v) {
                const clamped = Math.max(nf.minVal, Math.min(nf.maxVal, v));
                return nf.allowFloat ? (Math.round(clamped * 100) / 100) : Math.round(clamped);
            }
            function fmtVal(v) {
                const n = normVal(v);
                return nf.allowFloat ? String(Number(n.toFixed(2))) : String(Math.round(n));
            }
            function parseTxt(t) {
                const s = String(t || "").trim().replace(",", ".");
                return nf.allowFloat ? parseFloat(s) : parseInt(s, 10);
            }

            Layout.fillWidth: true
            spacing: 4

            Label {
                visible: nf.prefix !== ""
                text: nf.prefix
                Layout.preferredWidth: 18
                color: Theme.subtext
                font.pixelSize: Theme.fsS
                font.weight: Font.DemiBold
            }
            IconButton {
                glyph: "\uf068"
                size: 24; iconSize: 9
                onClicked: {
                    win.focusCanvas();
                    nf.committed(nf.normVal(nf.value - nf.step));
                }
            }
            Rectangle {
                Layout.fillWidth: true
                height: 28
                radius: Theme.radiusS
                color: Theme.surface3
                border.width: numIn.activeFocus ? 1.5 : 1
                border.color: numIn.activeFocus ? Theme.accent : Theme.border

                TextInput {
                    id: numIn
                    anchors {
                        left: parent.left; leftMargin: 6
                        right: unitLbl.left; rightMargin: 2
                        verticalCenter: parent.verticalCenter
                    }
                    text: nf.fmtVal(nf.value)
                    color: Theme.text
                    font.family: Theme.font
                    font.pixelSize: Theme.fsS + 1
                    horizontalAlignment: TextInput.AlignHCenter
                    selectByMouse: true
                    clip: true
                    selectionColor: Theme.accent
                    selectedTextColor: Theme.onAccent
                    validator: RegularExpressionValidator {
                        regularExpression: nf.allowFloat ? /^-?[0-9]{0,4}([.,][0-9]{0,2})?$/ : /^-?[0-9]{0,5}$/
                    }

                    function commitVal() {
                        const parsed = nf.parseTxt(numIn.text);
                        if (!isNaN(parsed) && isFinite(parsed)) {
                            const next = nf.normVal(parsed);
                            numIn.text = nf.fmtVal(next);
                            if (Math.abs(next - nf.value) > 0.0001) nf.committed(next);
                        } else {
                            numIn.text = nf.fmtVal(nf.value);
                        }
                    }

                    onAccepted: {
                        commitVal();
                        win.focusCanvas();
                    }
                    onActiveFocusChanged: {
                        if (activeFocus) selectAll();
                        else commitVal();
                    }
                    Keys.onUpPressed: e => {
                        const d = (e.modifiers & Qt.ShiftModifier) ? nf.step : nf.fineStep;
                        const parsed = nf.parseTxt(numIn.text);
                        const cur = isNaN(parsed) ? nf.value : parsed;
                        const next = nf.normVal(cur + d);
                        numIn.text = nf.fmtVal(next);
                        nf.committed(next);
                        e.accepted = true;
                    }
                    Keys.onDownPressed: e => {
                        const d = (e.modifiers & Qt.ShiftModifier) ? nf.step : nf.fineStep;
                        const parsed = nf.parseTxt(numIn.text);
                        const cur = isNaN(parsed) ? nf.value : parsed;
                        const next = nf.normVal(cur - d);
                        numIn.text = nf.fmtVal(next);
                        nf.committed(next);
                        e.accepted = true;
                    }
                    Keys.onEscapePressed: e => {
                        numIn.text = nf.fmtVal(nf.value);
                        win.focusCanvas();
                        e.accepted = true;
                    }
                }
                Connections {
                    target: nf
                    function onValueChanged() {
                        if (!numIn.activeFocus) numIn.text = nf.fmtVal(nf.value);
                    }
                    function onAllowFloatChanged() {
                        if (!numIn.activeFocus) numIn.text = nf.fmtVal(nf.value);
                    }
                }
                Label {
                    id: unitLbl
                    anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    text: nf.suffix
                    font.pixelSize: Theme.fsS - 1
                    color: Theme.subtext
                }
            }
            IconButton {
                glyph: "\uf067"
                size: 24; iconSize: 9
                onClicked: {
                    win.focusCanvas();
                    nf.committed(nf.normVal(nf.value + nf.step));
                }
            }
        }

        FocusScope {
            id: holder
            anchors.fill: parent
            focus: win.open

            // Dedicated focus target when on canvas (becomes activeFocus=false automatically when any TextInput is focused)
            Item {
                id: canvasFocusTarget
                focus: true
            }

            Keys.onPressed: e => {
                // If user is currently typing inside a TextInput, only intercept Escape to exit the field
                if (!canvasFocusTarget.activeFocus) {
                    if (e.key === Qt.Key_Escape) {
                        win.focusCanvas();
                        e.accepted = true;
                    }
                    return;
                }

                const ctrl = (e.modifiers & Qt.ControlModifier) !== 0;
                const shift = (e.modifiers & Qt.ShiftModifier) !== 0;
                const sel = win.selWidget;

                if (e.key === Qt.Key_Escape) {
                    if (win.shortcutsOpen) win.shortcutsOpen = false;
                    else Panels.close();
                    e.accepted = true;
                    return;
                }

                // Undo / Redo
                if (ctrl && e.key === Qt.Key_Z) {
                    if (shift) WidgetPresets.redo();
                    else WidgetPresets.undo();
                    e.accepted = true;
                    return;
                }
                if (ctrl && e.key === Qt.Key_Y) {
                    WidgetPresets.redo();
                    e.accepted = true;
                    return;
                }

                // Duplicate selected widget (Ctrl+D)
                if (ctrl && e.key === Qt.Key_D) {
                    if (sel) WidgetPresets.duplicateWidget(sel.id);
                    e.accepted = true;
                    return;
                }

                // Delete selected widget (Delete or Backspace)
                if (e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace) {
                    if (sel) WidgetPresets.deleteWidget(sel.id);
                    e.accepted = true;
                    return;
                }

                // Cycle widget selection (Tab / Shift+Tab / Backtab)
                if (e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab) {
                    const list = WidgetPresets.editingWidgets;
                    if (list.length > 0) {
                        const backwards = shift || e.key === Qt.Key_Backtab;
                        const curIdx = sel ? list.findIndex(w => w && w.id === sel.id) : -1;
                        const nextIdx = backwards
                            ? ((curIdx <= 0 ? list.length : curIdx) - 1)
                            : ((curIdx + 1) % list.length);
                        WidgetPresets.selectedWidgetId = list[nextIdx].id;
                    }
                    e.accepted = true;
                    return;
                }

                // Toggle Snap to Grid (G), Inspector Preview (H), Shortcuts Sheet (? / F1)
                if (!ctrl && e.key === Qt.Key_G) {
                    WidgetPresets.snapToGrid = !WidgetPresets.snapToGrid;
                    e.accepted = true;
                    return;
                }
                if (!ctrl && e.key === Qt.Key_H) {
                    win.inspectorVisible = !win.inspectorVisible;
                    e.accepted = true;
                    return;
                }
                if (e.key === Qt.Key_Question || e.key === Qt.Key_F1 || (shift && e.key === Qt.Key_Slash)) {
                    win.shortcutsOpen = !win.shortcutsOpen;
                    e.accepted = true;
                    return;
                }

                if (!sel) return;

                // Rename selected widget (F2)
                if (e.key === Qt.Key_F2) {
                    win.focusWidgetRename();
                    e.accepted = true;
                    return;
                }

                // Layer ordering: ] / PageUp = Forward (Ctrl/Shift = Front), [ / PageDown = Backward (Ctrl/Shift = Back)
                if (e.key === Qt.Key_BracketRight || e.key === Qt.Key_BraceRight || e.key === Qt.Key_PageUp) {
                    WidgetPresets.moveWidgetLayer(sel.id, (ctrl || shift || e.key === Qt.Key_BraceRight) ? "front" : "forward");
                    e.accepted = true;
                    return;
                }
                if (e.key === Qt.Key_BracketLeft || e.key === Qt.Key_BraceLeft || e.key === Qt.Key_PageDown) {
                    WidgetPresets.moveWidgetLayer(sel.id, (ctrl || shift || e.key === Qt.Key_BraceLeft) ? "back" : "backward");
                    e.accepted = true;
                    return;
                }

                // Rotation shortcuts: R / Shift+R = +15° / -15°, 0 = reset to 0°
                if (!ctrl && e.key === Qt.Key_R) {
                    const r = win.wrapAngle((sel.rotation ?? 0) + (shift ? -15 : 15));
                    win.patchSelected({ rotation: r }, "kbd-rot:" + sel.id);
                    e.accepted = true;
                    return;
                }
                if (!ctrl && !shift && e.key === Qt.Key_0) {
                    win.patchSelected({ rotation: 0 }, "");
                    e.accepted = true;
                    return;
                }

                // Arrow keys: Move widget (Shift = 1px, default = grid/5px) or Resize widget (Ctrl + Arrow)
                const isArrow = e.key === Qt.Key_Left || e.key === Qt.Key_Right || e.key === Qt.Key_Up || e.key === Qt.Key_Down;
                if (isArrow) {
                    const dx = e.key === Qt.Key_Left ? -1 : (e.key === Qt.Key_Right ? 1 : 0);
                    const dy = e.key === Qt.Key_Up ? -1 : (e.key === Qt.Key_Down ? 1 : 0);
                    if (ctrl) {
                        const rStep = shift ? 1 : (WidgetPresets.snapToGrid ? Math.max(2, WidgetPresets.gridSize) : 10);
                        const nw = Math.max(96, Math.min(canvasLayer.width - (sel.x ?? 0), Math.round((sel.width ?? 300) + dx * rStep)));
                        const nh = Math.max(48, Math.min(canvasLayer.height - (sel.y ?? 0), Math.round((sel.height ?? 150) + dy * rStep)));
                        win.patchSelected({ width: nw, height: nh }, "kbd-resize:" + sel.id);
                    } else {
                        const mStep = shift ? 1 : (WidgetPresets.snapToGrid ? Math.max(2, WidgetPresets.gridSize) : 5);
                        const nx = Math.max(0, Math.min(canvasLayer.width - (sel.width ?? 300), Math.round((sel.x ?? 40) + dx * mStep)));
                        const ny = Math.max(0, Math.min(canvasLayer.height - (sel.height ?? 150), Math.round((sel.y ?? 60) + dy * mStep)));
                        win.patchSelected({ x: nx, y: ny }, "kbd-move:" + sel.id);
                    }
                    e.accepted = true;
                }
            }

            // Subtle dark scrim (fades out when previewing whole desktop with inspector hidden)
            Rectangle {
                anchors.fill: parent
                color: Qt.rgba(0, 0, 0, (win.open && win.inspectorVisible) ? 0.22 : 0)
                Behavior on color { ColorAnimation { duration: Theme.anim } }

                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        WidgetPresets.selectedWidgetId = "";
                        win.shortcutsOpen = false;
                        win.focusCanvas();
                    }
                }
            }

            // Alignment grid overlay when snapToGrid is enabled and inspector is visible
            Canvas {
                id: gridCanvas
                anchors.fill: parent
                visible: win.open && win.inspectorVisible && WidgetPresets.snapToGrid
                opacity: 0.18
                property int step: Math.max(10, WidgetPresets.gridSize * 2)
                onStepChanged: requestPaint()
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                onVisibleChanged: if (visible) requestPaint()
                onPaint: {
                    const ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);
                    const s = Math.max(10, step);
                    ctx.strokeStyle = "#ffffff";
                    ctx.lineWidth = 1;
                    ctx.beginPath();
                    for (let x = 0; x < width; x += s) {
                        ctx.moveTo(x + 0.5, 0);
                        ctx.lineTo(x + 0.5, height);
                    }
                    for (let y = 0; y < height; y += s) {
                        ctx.moveTo(0, y + 0.5);
                        ctx.lineTo(width, y + 0.5);
                    }
                    ctx.stroke();
                }
            }

            // ==================== Interactive Widget Canvas (True Layer Stacking: index 0 = Back .. N-1 = Front) ====================
            Item {
                id: canvasLayer
                anchors.fill: parent
                z: 10

                Repeater {
                    model: win.visible ? WidgetPresets.editingWidgets : []
                    delegate: Item {
                        id: wBox
                        required property var modelData
                        required property int index

                        readonly property bool isSelected: WidgetPresets.selectedWidgetId === modelData.id

                        x: (isSelected && win.gizmoDragging) ? win.liveX : (modelData.x ?? 40)
                        y: (isSelected && win.gizmoDragging) ? win.liveY : (modelData.y ?? 60)
                        width: (isSelected && win.gizmoResizing) ? win.liveW : (modelData.width ?? 300)
                        height: (isSelected && win.gizmoResizing) ? win.liveH : (modelData.height ?? 150)
                        rotation: (isSelected && win.gizmoRotating) ? win.liveRot : (modelData.rotation ?? 0)
                        // Render strictly in true layer order so overlapping layers match the live desktop
                        z: index + 1

                        DesktopWidgetView {
                            id: wView
                            anchors.fill: parent
                            widget: wBox.modelData
                            editMode: true
                        }

                        // Subtle hover outline for unselected widgets
                        Rectangle {
                            visible: !wBox.isSelected && moveMa.containsMouse
                            anchors.centerIn: parent
                            width: (wView.isCircularCard ? Math.min(parent.width, parent.height) : parent.width) + 4
                            height: (wView.isCircularCard ? Math.min(parent.width, parent.height) : parent.height) + 4
                            radius: wView.cardRadius + 2
                            color: "transparent"
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.45)
                        }

                        // Drag-to-move mouse area over widget body
                        MouseArea {
                            id: moveMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: (wBox.isSelected && win.gizmoDragging) ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                            property real startMouseX: 0
                            property real startMouseY: 0
                            property real origX: 0
                            property real origY: 0

                            onPressed: m => {
                                WidgetPresets.selectedWidgetId = wBox.modelData.id;
                                win.focusCanvas();
                                const pt = moveMa.mapToItem(canvasLayer, m.x, m.y);
                                startMouseX = pt.x;
                                startMouseY = pt.y;
                                origX = wBox.modelData.x ?? 40;
                                origY = wBox.modelData.y ?? 60;
                                win.liveX = origX;
                                win.liveY = origY;
                                win.liveW = wBox.modelData.width ?? 300;
                                win.liveH = wBox.modelData.height ?? 150;
                                win.liveRot = wBox.modelData.rotation ?? 0;
                                win.gizmoDragging = true;
                            }
                            onDoubleClicked: {
                                win.inspectorVisible = true;
                                win.focusCanvas();
                            }
                            onPositionChanged: m => {
                                if (!pressed || !win.gizmoDragging || !wBox.isSelected) return;
                                const pt = moveMa.mapToItem(canvasLayer, m.x, m.y);
                                const nx = Math.max(0, Math.min(canvasLayer.width - wBox.width, origX + (pt.x - startMouseX)));
                                const ny = Math.max(0, Math.min(canvasLayer.height - wBox.height, origY + (pt.y - startMouseY)));
                                win.liveX = WidgetPresets.snap(nx);
                                win.liveY = WidgetPresets.snap(ny);
                            }
                            onReleased: {
                                if (win.gizmoDragging && wBox.isSelected) {
                                    win.gizmoDragging = false;
                                    const rx = Math.round(win.liveX);
                                    const ry = Math.round(win.liveY);
                                    if (rx !== Math.round(wBox.modelData.x ?? 40) || ry !== Math.round(wBox.modelData.y ?? 60)) {
                                        WidgetPresets.updateWidget(wBox.modelData.id, { x: rx, y: ry }, "");
                                    }
                                }
                            }
                            onCanceled: win.gizmoDragging = false
                        }
                    }
                }
            }

            // ==================== Selected Widget Handles Overlay (Unoccluded above all layers) ====================
            Item {
                id: selectedGizmo
                visible: !!win.selWidget
                z: 35
                readonly property bool isCirc: !!win.selWidget && (win.selWidget.type === "analog-clock" || win.selWidget.type === "image") && win.selWidget.circularCard === true
                readonly property real cRad: isCirc
                    ? (Math.min(width, height) / 2)
                    : ((win.selWidget && win.selWidget.cornerRadius !== undefined && win.selWidget.cornerRadius >= 0)
                        ? Math.min(win.selWidget.cornerRadius, Math.min(width, height) / 2)
                        : Theme.radiusL)

                x: win.gizmoDragging ? win.liveX : (win.selWidget?.x ?? 40)
                y: win.gizmoDragging ? win.liveY : (win.selWidget?.y ?? 60)
                width: win.gizmoResizing ? win.liveW : (win.selWidget?.width ?? 300)
                height: win.gizmoResizing ? win.liveH : (win.selWidget?.height ?? 150)
                rotation: win.gizmoRotating ? win.liveRot : (win.selWidget?.rotation ?? 0)

                // Selection outline matching widget shape & corner radius
                Rectangle {
                    anchors.centerIn: parent
                    width: (selectedGizmo.isCirc ? Math.min(parent.width, parent.height) : parent.width) + 4
                    height: (selectedGizmo.isCirc ? Math.min(parent.width, parent.height) : parent.height) + 4
                    radius: selectedGizmo.cRad + 2
                    color: "transparent"
                    border.width: 2
                    border.color: Theme.accent
                }

                // Top rotation handle
                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: -30
                    width: 24; height: 30

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 18; width: 2; height: 12
                        color: Theme.accent
                    }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 0; width: 22; height: 22; radius: 11
                        color: Theme.accent
                        border.width: 2; border.color: Theme.bg
                        Icon {
                            anchors.centerIn: parent
                            text: "\uf01e"
                            font.pixelSize: 10
                            tint: Theme.onAccent
                        }
                        MouseArea {
                            id: rotMa
                            anchors.fill: parent
                            anchors.margins: -5
                            cursorShape: Qt.CrossCursor
                            onPressed: {
                                win.focusCanvas();
                                win.liveRot = win.selWidget?.rotation ?? 0;
                                win.gizmoRotating = true;
                            }
                            onPositionChanged: m => {
                                if (!pressed || !win.gizmoRotating || !win.selWidget) return;
                                const pt = rotMa.mapToItem(canvasLayer, m.x, m.y);
                                const cx = selectedGizmo.x + selectedGizmo.width / 2;
                                const cy = selectedGizmo.y + selectedGizmo.height / 2;
                                let deg = Math.atan2(pt.y - cy, pt.x - cx) * 180 / Math.PI + 90;
                                while (deg > 180) deg -= 360;
                                while (deg < -180) deg += 360;
                                deg = WidgetPresets.snapToGrid ? (Math.round(deg / 5) * 5) : (Math.round(deg * 100) / 100);
                                win.liveRot = deg;
                            }
                            onReleased: {
                                if (win.gizmoRotating && win.selWidget) {
                                    win.gizmoRotating = false;
                                    const finalRot = WidgetPresets.snapToGrid ? Math.round(win.liveRot) : (Math.round(win.liveRot * 100) / 100);
                                    WidgetPresets.updateWidget(win.selWidget.id, { rotation: finalRot }, "");
                                }
                            }
                            onCanceled: win.gizmoRotating = false
                        }
                    }
                }

                // Floating header badge with geometry + quick layer & duplicate/delete actions
                Rectangle {
                    y: selectedGizmo.y < 68 ? selectedGizmo.height + 8 : -62
                    x: 0
                    height: 28
                    width: Math.max(badgeRow.implicitWidth + 16, 180)
                    radius: 8
                    color: Theme.bg
                    border.width: 1
                    border.color: Theme.accent

                    RowLayout {
                        id: badgeRow
                        anchors { fill: parent; leftMargin: 8; rightMargin: 6 }
                        spacing: 5
                        Icon {
                            text: win.selWidget ? win.typeMeta(win.selWidget.type).glyph : "\uf009"
                            font.pixelSize: 11
                            tint: Theme.accent
                        }
                        Label {
                            text: (win.selWidget ? win.widgetSummary(win.selWidget) : "")
                                + " · L" + (win.selLayerIndex + 1) + "/" + WidgetPresets.editingWidgets.length
                                + "  (" + Math.round(selectedGizmo.x) + ", " + Math.round(selectedGizmo.y) + ") · "
                                + Math.round(selectedGizmo.width) + "×" + Math.round(selectedGizmo.height)
                                + (Math.abs(selectedGizmo.rotation) >= 0.01 ? (" · " + win.formatAngle(selectedGizmo.rotation) + "°") : "")
                            font.pixelSize: Theme.fsS - 1
                            font.weight: Font.DemiBold
                        }
                        IconButton {
                            glyph: "\uf107"
                            size: 20; iconSize: 10
                            opacity: win.selLayerIndex > 0 ? 1 : 0.35
                            onClicked: { win.focusCanvas(); if (win.selWidget) WidgetPresets.moveWidgetLayer(win.selWidget.id, "backward"); }
                        }
                        IconButton {
                            glyph: "\uf106"
                            size: 20; iconSize: 10
                            opacity: win.selLayerIndex >= 0 && win.selLayerIndex < WidgetPresets.editingWidgets.length - 1 ? 1 : 0.35
                            onClicked: { win.focusCanvas(); if (win.selWidget) WidgetPresets.moveWidgetLayer(win.selWidget.id, "forward"); }
                        }
                        IconButton {
                            glyph: "\uf24d"
                            size: 20; iconSize: 10
                            onClicked: { win.focusCanvas(); if (win.selWidget) WidgetPresets.duplicateWidget(win.selWidget.id); }
                        }
                        IconButton {
                            glyph: "\uf1f8"
                            size: 20; iconSize: 10
                            onClicked: { win.focusCanvas(); if (win.selWidget) WidgetPresets.deleteWidget(win.selWidget.id); }
                        }
                    }
                }

                // Right edge resize handle
                Rectangle {
                    anchors.right: parent.right
                    anchors.rightMargin: -6
                    anchors.verticalCenter: parent.verticalCenter
                    width: 12; height: Math.min(48, parent.height * 0.5)
                    radius: 6
                    color: Theme.accent
                    border.width: 1; border.color: Theme.bg
                    MouseArea {
                        id: rightResizeMa
                        anchors.fill: parent
                        anchors.margins: -4
                        cursorShape: Qt.SizeHorCursor
                        property real startX: 0
                        property real origW: 0
                        onPressed: m => {
                            win.focusCanvas();
                            const pt = rightResizeMa.mapToItem(canvasLayer, m.x, m.y);
                            startX = pt.x;
                            origW = win.selWidget?.width ?? 300;
                            win.liveW = origW;
                            win.liveH = win.selWidget?.height ?? 150;
                            win.gizmoResizing = true;
                        }
                        onPositionChanged: m => {
                            if (!pressed || !win.gizmoResizing || !win.selWidget) return;
                            const pt = rightResizeMa.mapToItem(canvasLayer, m.x, m.y);
                            const nw = Math.max(96, Math.min(canvasLayer.width - selectedGizmo.x, origW + (pt.x - startX)));
                            win.liveW = WidgetPresets.snap(nw);
                        }
                        onReleased: {
                            if (win.gizmoResizing && win.selWidget) {
                                win.gizmoResizing = false;
                                WidgetPresets.updateWidget(win.selWidget.id, { width: Math.round(win.liveW) }, "");
                            }
                        }
                        onCanceled: win.gizmoResizing = false
                    }
                }

                // Bottom edge resize handle
                Rectangle {
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: -6
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(48, parent.width * 0.5); height: 12
                    radius: 6
                    color: Theme.accent
                    border.width: 1; border.color: Theme.bg
                    MouseArea {
                        id: bottomResizeMa
                        anchors.fill: parent
                        anchors.margins: -4
                        cursorShape: Qt.SizeVerCursor
                        property real startY: 0
                        property real origH: 0
                        onPressed: m => {
                            win.focusCanvas();
                            const pt = bottomResizeMa.mapToItem(canvasLayer, m.x, m.y);
                            startY = pt.y;
                            origH = win.selWidget?.height ?? 150;
                            win.liveW = win.selWidget?.width ?? 300;
                            win.liveH = origH;
                            win.gizmoResizing = true;
                        }
                        onPositionChanged: m => {
                            if (!pressed || !win.gizmoResizing || !win.selWidget) return;
                            const pt = bottomResizeMa.mapToItem(canvasLayer, m.x, m.y);
                            const nh = Math.max(48, Math.min(canvasLayer.height - selectedGizmo.y, origH + (pt.y - startY)));
                            win.liveH = WidgetPresets.snap(nh);
                        }
                        onReleased: {
                            if (win.gizmoResizing && win.selWidget) {
                                win.gizmoResizing = false;
                                WidgetPresets.updateWidget(win.selWidget.id, { height: Math.round(win.liveH) }, "");
                            }
                        }
                        onCanceled: win.gizmoResizing = false
                    }
                }

                // Bottom-right corner resize handle
                Rectangle {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.rightMargin: -7
                    anchors.bottomMargin: -7
                    width: 16; height: 16
                    radius: 8
                    color: Theme.accent
                    border.width: 2; border.color: Theme.bg
                    MouseArea {
                        id: cornerResizeMa
                        anchors.fill: parent
                        anchors.margins: -4
                        cursorShape: Qt.SizeFDiagCursor
                        property real startX: 0
                        property real startY: 0
                        property real origW: 0
                        property real origH: 0
                        onPressed: m => {
                            win.focusCanvas();
                            const pt = cornerResizeMa.mapToItem(canvasLayer, m.x, m.y);
                            startX = pt.x;
                            startY = pt.y;
                            origW = win.selWidget?.width ?? 300;
                            origH = win.selWidget?.height ?? 150;
                            win.liveW = origW;
                            win.liveH = origH;
                            win.gizmoResizing = true;
                        }
                        onPositionChanged: m => {
                            if (!pressed || !win.gizmoResizing || !win.selWidget) return;
                            const pt = cornerResizeMa.mapToItem(canvasLayer, m.x, m.y);
                            const nw = Math.max(96, Math.min(canvasLayer.width - selectedGizmo.x, origW + (pt.x - startX)));
                            const nh = Math.max(48, Math.min(canvasLayer.height - selectedGizmo.y, origH + (pt.y - startY)));
                            win.liveW = WidgetPresets.snap(nw);
                            win.liveH = WidgetPresets.snap(nh);
                        }
                        onReleased: {
                            if (win.gizmoResizing && win.selWidget) {
                                win.gizmoResizing = false;
                                WidgetPresets.updateWidget(win.selWidget.id, {
                                    width: Math.round(win.liveW),
                                    height: Math.round(win.liveH)
                                }, "");
                            }
                        }
                        onCanceled: win.gizmoResizing = false
                    }
                }
            }

            // ==================== Top Floating Status Banner ====================
            Rectangle {
                anchors.top: parent.top
                anchors.topMargin: 14
                anchors.horizontalCenter: parent.horizontalCenter
                height: 40
                width: bannerRow.implicitWidth + 28
                radius: 20
                color: Theme.panel
                border.width: 1
                border.color: Theme.border
                z: 45

                RowLayout {
                    id: bannerRow
                    anchors.centerIn: parent
                    spacing: 12

                    Icon { text: "\uf009"; tint: Theme.accent; font.pixelSize: 14 }
                    Label {
                        text: "Editing Preset: " + (WidgetPresets.editingPreset?.name ?? "Default")
                        font.weight: Font.DemiBold
                    }
                    Rectangle { width: 1; height: 18; color: Theme.border }
                    Label {
                        text: (WidgetPresets.editingPresetId === WidgetPresets.activePresetId)
                            ? "Active on current wallpaper"
                            : ("Current wallpaper uses: " + (WidgetPresets.activePreset?.name ?? "Default"))
                        font.pixelSize: Theme.fsS
                        color: (WidgetPresets.editingPresetId === WidgetPresets.activePresetId) ? Theme.ok : Theme.subtext
                    }
                    Button {
                        visible: WidgetPresets.editingPresetId !== WidgetPresets.activePresetId && Wallpaper.current !== ""
                        text: "Use on Current Wallpaper"
                        primary: true
                        implicitHeight: 26
                        onClicked: WidgetPresets.assignPresetToWallpaper(Wallpaper.current, WidgetPresets.editingPresetId)
                    }
                    Rectangle { width: 1; height: 18; color: Theme.border }
                    IconButton {
                        glyph: "\uf0e2"
                        size: 28; iconSize: 11
                        opacity: WidgetPresets.canUndo ? 1 : 0.35
                        onClicked: { win.focusCanvas(); WidgetPresets.undo(); }
                    }
                    IconButton {
                        glyph: "\uf01e"
                        size: 28; iconSize: 11
                        opacity: WidgetPresets.canRedo ? 1 : 0.35
                        onClicked: { win.focusCanvas(); WidgetPresets.redo(); }
                    }
                    IconButton {
                        glyph: "\uf11c"
                        size: 28; iconSize: 12
                        active: win.shortcutsOpen
                        onClicked: { win.focusCanvas(); win.shortcutsOpen = !win.shortcutsOpen; }
                    }
                    Button {
                        text: win.inspectorVisible ? "Hide Panel (H)" : "Show Panel (H)"
                        glyph: win.inspectorVisible ? "\uf070" : "\uf06e"
                        implicitHeight: 28
                        onClicked: { win.focusCanvas(); win.inspectorVisible = !win.inspectorVisible; }
                    }
                    Button {
                        text: "Done"
                        glyph: "\uf00c"
                        primary: true
                        implicitHeight: 28
                        onClicked: Panels.close()
                    }
                }
            }

            // ==================== Keyboard Shortcuts Cheat-Sheet Popover ====================
            PopupCard {
                id: shortcutsCard
                shown: win.open && win.shortcutsOpen
                visible: opacity > 0.01
                width: 440
                height: scCol.implicitHeight + 32
                anchors.top: parent.top
                anchors.topMargin: 64
                anchors.horizontalCenter: parent.horizontalCenter
                slideY: -12
                z: 60

                ColumnLayout {
                    id: scCol
                    anchors { fill: parent; margins: 16 }
                    spacing: 8
                    RowLayout {
                        Layout.fillWidth: true
                        Icon { text: "\uf11c"; tint: Theme.accent; font.pixelSize: 15 }
                        Label { text: "Editor Keyboard Shortcuts"; font.weight: Font.Bold; font.pixelSize: Theme.fsM + 1; Layout.fillWidth: true }
                        IconButton { glyph: "\uf00d"; size: 26; iconSize: 11; onClicked: { win.shortcutsOpen = false; win.focusCanvas(); } }
                    }
                    Rectangle { Layout.fillWidth: true; height: 1; color: Theme.border }
                    Repeater {
                        model: [
                            ["Del / Backspace", "Delete selected widget"],
                            ["F2", "Rename selected widget"],
                            ["Ctrl + D", "Duplicate selected widget"],
                            ["Ctrl + Z / Ctrl + Y", "Undo / Redo"],
                            ["Arrow Keys", "Move selected widget (grid step)"],
                            ["Shift + Arrows", "Fine-nudge widget by 1 px"],
                            ["Ctrl + Arrows", "Resize selected widget"],
                            ["] / [  (or PgUp / PgDn)", "Bring forward / Send backward"],
                            ["Shift + ] / Shift + [", "Bring to front / Send to back"],
                            ["R / Shift + R / 0", "Rotate +15° / -15° / Reset 0°"],
                            ["Tab / Shift + Tab", "Select next / previous widget"],
                            ["G / H / ?", "Toggle Snap / Panel / Shortcuts"],
                            ["Esc", "Unfocus input or exit editor"]
                        ]
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 10
                            Rectangle {
                                height: 24; width: 170; radius: 6; color: Theme.surface2; border.width: 1; border.color: Theme.border
                                Label { anchors.centerIn: parent; text: modelData[0]; font.family: "monospace"; font.pixelSize: Theme.fsS }
                            }
                            Label { Layout.fillWidth: true; text: modelData[1]; font.pixelSize: Theme.fsS + 1; color: Theme.subtext }
                        }
                    }
                }
            }

            // ==================== Dockable Inspector Panel ====================
            PopupCard {
                id: inspector
                shown: win.open && win.inspectorVisible
                visible: opacity > 0.01
                width: 430
                height: parent.height - 32
                y: 16
                x: WidgetPresets.inspectorSide === "left" ? 16 : (parent.width - width - 16)
                slideX: WidgetPresets.inspectorSide === "left" ? -28 : 28
                z: 50
                clip: true

                Behavior on x { NumberAnimation { duration: Theme.animSlow; easing.type: Easing.OutQuint } }

                // Clicking empty space inside the inspector returns focus from TextInputs back to canvas shortcuts
                MouseArea {
                    anchors.fill: parent
                    onPressed: win.focusCanvas()
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 10

                    // Inspector Header
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        IconButton {
                            glyph: WidgetPresets.inspectorSide === "left" ? "\uf061" : "\uf060"
                            size: 30; iconSize: 12
                            onClicked: { win.focusCanvas(); WidgetPresets.inspectorSide = (WidgetPresets.inspectorSide === "left" ? "right" : "left"); }
                        }
                        Column {
                            Layout.fillWidth: true
                            Label { text: "Widget Editor"; font.pixelSize: Theme.fsL; font.weight: Font.Bold }
                            Label {
                                text: WidgetPresets.editingWidgets.length + " widgets in \"" + (WidgetPresets.editingPreset?.name ?? "Default") + "\""
                                font.pixelSize: Theme.fsS
                                color: Theme.subtext
                            }
                        }
                        Chip {
                            text: "Snap"
                            glyph: "\uf00a"
                            active: WidgetPresets.snapToGrid
                            onClicked: { win.focusCanvas(); WidgetPresets.snapToGrid = !WidgetPresets.snapToGrid; }
                        }
                        IconButton {
                            glyph: "\uf11c"
                            size: 30; iconSize: 12
                            active: win.shortcutsOpen
                            onClicked: { win.focusCanvas(); win.shortcutsOpen = !win.shortcutsOpen; }
                        }
                        IconButton {
                            glyph: "\uf070"
                            size: 30; iconSize: 12
                            onClicked: { win.focusCanvas(); win.inspectorVisible = false; }
                        }
                        IconButton {
                            glyph: "\uf00d"
                            size: 30; iconSize: 12
                            onClicked: Panels.close()
                        }
                    }

                    // Tab Bar
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: [
                                { id: "properties", label: "Properties", glyph: "\uf1de" },
                                { id: "add",        label: "Add Widget", glyph: "\uf067" },
                                { id: "presets",    label: "Presets & Wallpapers", glyph: "\uf03e" }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool cur: win.activeTab === modelData.id
                                Layout.fillWidth: true
                                height: 34
                                radius: Theme.radiusS + 2
                                color: cur ? Theme.accent : (tabMa.containsMouse ? Theme.surface3 : Theme.surface2)
                                Behavior on color { ColorAnimation { duration: Theme.animFast } }
                                Row {
                                    anchors.centerIn: parent
                                    spacing: 6
                                    Icon { text: modelData.glyph; font.pixelSize: 11; tint: cur ? Theme.onAccent : Theme.subtext }
                                    Label {
                                        text: modelData.label
                                        font.pixelSize: Theme.fsS
                                        font.weight: cur ? Font.DemiBold : Font.Medium
                                        color: cur ? Theme.onAccent : Theme.text
                                    }
                                }
                                MouseArea {
                                    id: tabMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: win.activeTab = modelData.id
                                }
                            }
                        }
                    }

                    Rectangle { Layout.fillWidth: true; height: 1; color: Theme.border }

                    // ==================== Tab Content Scroll Area ====================
                    Flickable {
                        id: tabScroll
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentHeight: tabBody.implicitHeight + 28
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        ColumnLayout {
                            id: tabBody
                            width: tabScroll.width
                            spacing: 12

                            // =========================================================================
                            // TAB 1: PRESETS & WALLPAPER ASSIGNMENT
                            // =========================================================================
                            ColumnLayout {
                                Layout.fillWidth: true
                                visible: win.activeTab === "presets"
                                spacing: 10

                                Label {
                                    text: "WIDGET PRESETS"
                                    color: Theme.accent
                                    font.pixelSize: Theme.fsS
                                    font.weight: Font.Bold
                                    font.letterSpacing: 0.8
                                }
                                Label {
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    text: "Select a preset to edit its widgets. Any wallpaper without a specific preset automatically uses the Default preset."
                                    font.pixelSize: Theme.fsS
                                    color: Theme.subtext
                                }

                                // List of presets
                                Repeater {
                                    model: win.visible && win.activeTab === "presets" ? WidgetPresets.presetList : []
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool isEditing: WidgetPresets.editingPresetId === modelData.id
                                        readonly property bool isActiveForCurrentWp: WidgetPresets.activePresetId === modelData.id
                                        Layout.fillWidth: true
                                        height: 46
                                        radius: Theme.radiusS + 2
                                        color: isEditing ? Theme.accentDim : Theme.surface2
                                        border.width: isEditing ? 1.5 : 1
                                        border.color: isEditing ? Theme.accent : Theme.border

                                        RowLayout {
                                            anchors { fill: parent; leftMargin: 12; rightMargin: 10 }
                                            spacing: 8

                                            Icon {
                                                text: modelData.id === "default" ? "\uf005" : "\uf009"
                                                font.pixelSize: 13
                                                tint: isEditing ? Theme.accent : Theme.subtext
                                            }
                                            Column {
                                                Layout.fillWidth: true
                                                Label {
                                                    text: modelData.name + (modelData.id === "default" ? " (Fallback)" : "")
                                                    font.weight: isEditing ? Font.Bold : Font.Medium
                                                }
                                                Label {
                                                    text: (modelData.widgets?.length ?? 0) + " widgets" + (isActiveForCurrentWp ? " · Active on current wallpaper" : "")
                                                    font.pixelSize: Theme.fsS - 1
                                                    color: isActiveForCurrentWp ? Theme.accent : Theme.subtext
                                                }
                                            }
                                            Button {
                                                text: isEditing ? "Editing" : "Edit"
                                                primary: isEditing
                                                implicitHeight: 28
                                                onClicked: {
                                                    WidgetPresets.editingPresetId = modelData.id;
                                                    const w = WidgetPresets.editingWidgets;
                                                    WidgetPresets.selectedWidgetId = w.length > 0 ? w[0].id : "";
                                                }
                                            }
                                            IconButton {
                                                visible: modelData.id !== "default"
                                                glyph: "\uf1f8"
                                                size: 28; iconSize: 11
                                                onClicked: WidgetPresets.deletePreset(modelData.id)
                                            }
                                        }
                                    }
                                }

                                // Create new preset card
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: createCol.implicitHeight + 20
                                    radius: Theme.radiusS + 2
                                    color: Theme.surface2
                                    border.width: 1; border.color: Theme.border

                                    ColumnLayout {
                                        id: createCol
                                        anchors { fill: parent; margins: 10 }
                                        spacing: 8
                                        Label { text: "Create New Preset"; font.weight: Font.DemiBold; font.pixelSize: Theme.fsS + 1 }
                                        TextField {
                                            id: newPresetNameInput
                                            Layout.fillWidth: true
                                            height: 34
                                            placeholder: "Preset name (e.g. Minimal, Cyberpunk, Work)…"
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Button {
                                                Layout.fillWidth: true
                                                text: "Clone Current"
                                                glyph: "\uf24d"
                                                primary: true
                                                onClicked: {
                                                    WidgetPresets.createPreset(newPresetNameInput.text, WidgetPresets.editingPresetId);
                                                    newPresetNameInput.text = "";
                                                }
                                            }
                                            Button {
                                                Layout.fillWidth: true
                                                text: "Create Starter"
                                                glyph: "\uf067"
                                                onClicked: {
                                                    WidgetPresets.createPreset(newPresetNameInput.text, "");
                                                    newPresetNameInput.text = "";
                                                }
                                            }
                                        }
                                    }
                                }

                                // Rename or Reset currently editing preset
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: manageCol.implicitHeight + 20
                                    radius: Theme.radiusS + 2
                                    color: Theme.surface2
                                    border.width: 1; border.color: Theme.border

                                    ColumnLayout {
                                        id: manageCol
                                        anchors { fill: parent; margins: 10 }
                                        spacing: 8
                                        Label {
                                            text: "Manage \"" + (WidgetPresets.editingPreset?.name ?? "Default") + "\""
                                            font.weight: Font.DemiBold
                                            font.pixelSize: Theme.fsS + 1
                                        }
                                        RowLayout {
                                            visible: WidgetPresets.editingPresetId !== "default"
                                            Layout.fillWidth: true
                                            spacing: 8
                                            TextField {
                                                id: renameInput
                                                Layout.fillWidth: true
                                                height: 34
                                                placeholder: "New preset name…"
                                                text: WidgetPresets.editingPreset?.name ?? ""
                                                onAccepted: if (text.trim()) WidgetPresets.renamePreset(WidgetPresets.editingPresetId, text)
                                            }
                                            Button {
                                                text: "Rename"
                                                onClicked: if (renameInput.text.trim()) WidgetPresets.renamePreset(WidgetPresets.editingPresetId, renameInput.text)
                                            }
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Button {
                                                visible: WidgetPresets.editingPresetId === "default"
                                                Layout.fillWidth: true
                                                text: "Reset Default Preset to Factory Layout"
                                                glyph: "\uf021"
                                                danger: true
                                                onClicked: WidgetPresets.resetDefaultPreset()
                                            }
                                            Button {
                                                visible: WidgetPresets.editingPresetId !== "default"
                                                Layout.fillWidth: true
                                                text: "Delete Preset"
                                                glyph: "\uf1f8"
                                                danger: true
                                                onClicked: WidgetPresets.deletePreset(WidgetPresets.editingPresetId)
                                            }
                                        }
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; height: 1; color: Theme.border; Layout.topMargin: 4; Layout.bottomMargin: 4 }

                                // Current Wallpaper Preset & Accent Assignment
                                Label {
                                    text: "CURRENT WALLPAPER PRESET & ACCENT"
                                    color: Theme.accent
                                    font.pixelSize: Theme.fsS
                                    font.weight: Font.Bold
                                    font.letterSpacing: 0.8
                                }
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: curWpCol.implicitHeight + 20
                                    radius: Theme.radiusS + 2
                                    color: Theme.surface2
                                    border.width: 1; border.color: Theme.border

                                    ColumnLayout {
                                        id: curWpCol
                                        anchors { fill: parent; margins: 10 }
                                        spacing: 8

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 10
                                            Rectangle {
                                                width: 64; height: 42; radius: 6; color: Theme.surface3; clip: true
                                                Image {
                                                    anchors.fill: parent
                                                    source: win.visible && Wallpaper.current ? "file://" + Wallpaper.current : ""
                                                    fillMode: Image.PreserveAspectCrop
                                                    sourceSize: Qt.size(128, 84)
                                                    asynchronous: true
                                                    cache: false
                                                }
                                            }
                                            Column {
                                                Layout.fillWidth: true
                                                Label {
                                                    width: parent.width
                                                    text: Wallpaper.current ? Wallpaper.current.split("/").pop() : "No wallpaper set"
                                                    font.weight: Font.DemiBold
                                                }
                                                Label {
                                                    width: parent.width
                                                    text: (WidgetPresets.wallpaperMap && WidgetPresets.wallpaperMap[Wallpaper.current])
                                                        ? ("Preset: " + (WidgetPresets.presets[WidgetPresets.wallpaperMap[Wallpaper.current]]?.name ?? "Default"))
                                                        : "Preset: Default"
                                                    font.pixelSize: Theme.fsS
                                                    color: Theme.subtext
                                                }
                                            }
                                        }

                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            Repeater {
                                                model: win.visible && win.activeTab === "presets" ? WidgetPresets.presetList : []
                                                delegate: Chip {
                                                    required property var modelData
                                                    readonly property string assignedId: WidgetPresets.presetForWallpaper(Wallpaper.current)
                                                    text: modelData.id === "default" ? (modelData.name + " (Default)") : modelData.name
                                                    active: assignedId === modelData.id
                                                    onClicked: {
                                                        win.focusCanvas();
                                                        WidgetPresets.assignPresetToWallpaper(Wallpaper.current, modelData.id);
                                                        WidgetPresets.editingPresetId = modelData.id;
                                                    }
                                                }
                                            }
                                        }

                                        Rectangle { Layout.fillWidth: true; height: 1; color: Theme.border }

                                        // Per-wallpaper accent color controls
                                        Label {
                                            readonly property string wpAcc: Wallpaper.customAccentFor(Wallpaper.current)
                                            text: Wallpaper.isExtractedAccent(Wallpaper.current)
                                                ? ("Wallpaper Accent: " + wpAcc + " (Extracted from image)")
                                                : (wpAcc !== ""
                                                    ? ("Wallpaper Accent: " + wpAcc + " (Custom)")
                                                    : ("Wallpaper Accent: Default (" + Theme.hex(Theme.defaultAppearanceAccent) + " from Appearance)"))
                                            font.pixelSize: Theme.fsS
                                            font.weight: Font.DemiBold
                                            color: Theme.subtext
                                        }
                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 5
                                            Chip {
                                                implicitHeight: 24
                                                text: "Default"
                                                active: Wallpaper.isDefaultAccent(Wallpaper.current)
                                                onClicked: { win.focusCanvas(); Wallpaper.setCustomAccent(Wallpaper.current, ""); }
                                            }
                                            Chip {
                                                implicitHeight: 24
                                                glyph: "\uf1fb"
                                                text: "Extract from image"
                                                active: Wallpaper.isExtractedAccent(Wallpaper.current)
                                                onClicked: { win.focusCanvas(); Wallpaper.setCustomAccent(Wallpaper.current, "auto"); }
                                            }
                                            Repeater {
                                                model: WidgetPresets.colorSwatches.filter(c => c !== "")
                                                delegate: Rectangle {
                                                    required property string modelData
                                                    readonly property bool isCur: Wallpaper.manualAccentFor(Wallpaper.current).toLowerCase() === modelData.toLowerCase()
                                                    width: 24; height: 24; radius: 12
                                                    color: modelData
                                                    border.width: isCur ? 2.5 : 1
                                                    border.color: isCur ? Theme.text : Theme.border
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: { win.focusCanvas(); Wallpaper.setCustomAccent(Wallpaper.current, modelData); }
                                                    }
                                                }
                                            }
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            TextField {
                                                id: editorWpAccentField
                                                Layout.fillWidth: true
                                                height: 30
                                                placeholder: "Custom hex (#7aa2f7) or empty for Appearance default"
                                                text: Wallpaper.manualAccentFor(Wallpaper.current)
                                                onAccepted: {
                                                    const v = text.trim();
                                                    if (v === "" || /^#[0-9a-fA-F]{6}$/.test(v))
                                                        Wallpaper.setCustomAccent(Wallpaper.current, v);
                                                    win.focusCanvas();
                                                }
                                            }
                                            Button {
                                                text: "Set"
                                                implicitHeight: 28
                                                onClicked: {
                                                    const v = editorWpAccentField.text.trim();
                                                    if (v === "" || /^#[0-9a-fA-F]{6}$/.test(v))
                                                        Wallpaper.setCustomAccent(Wallpaper.current, v);
                                                    win.focusCanvas();
                                                }
                                            }
                                        }
                                    }
                                }

                                // Per-Wallpaper Assignment Library
                                Label {
                                    text: "ASSIGN PRESETS TO WALLPAPERS (" + Wallpaper.files.length + ")"
                                    color: Theme.accent
                                    font.pixelSize: Theme.fsS
                                    font.weight: Font.Bold
                                    font.letterSpacing: 0.8
                                    Layout.topMargin: 4
                                }
                                Label {
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    text: "Assign a widget preset to any wallpaper. Switching wallpapers will automatically switch your desktop widgets!"
                                    font.pixelSize: Theme.fsS
                                    color: Theme.subtext
                                }

                                Repeater {
                                    model: win.visible && win.activeTab === "presets" ? Wallpaper.files : []
                                    delegate: Rectangle {
                                        id: wpRow
                                        required property string modelData
                                        readonly property bool isCurrentWp: modelData === Wallpaper.current
                                        readonly property string wpPresetId: {
                                            const _ = WidgetPresets.revision;
                                            return WidgetPresets.presetForWallpaper(modelData);
                                        }
                                        readonly property bool hasExplicitPreset: {
                                            const _ = WidgetPresets.revision;
                                            return !!(WidgetPresets.wallpaperMap && WidgetPresets.wallpaperMap[modelData] && WidgetPresets.presets[WidgetPresets.wallpaperMap[modelData]]);
                                        }

                                        Layout.fillWidth: true
                                        implicitHeight: wpItemCol.implicitHeight + 16
                                        radius: Theme.radiusS + 2
                                        color: isCurrentWp ? Theme.accentDim : Theme.surface2
                                        border.width: isCurrentWp ? 1.5 : 1
                                        border.color: isCurrentWp ? Theme.accent : Theme.border

                                        ColumnLayout {
                                            id: wpItemCol
                                            anchors { fill: parent; margins: 8 }
                                            spacing: 6

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                Rectangle {
                                                    width: 56; height: 36; radius: 5; color: Theme.surface3; clip: true
                                                    Image {
                                                        anchors.fill: parent
                                                        source: "file://" + wpRow.modelData
                                                        fillMode: Image.PreserveAspectCrop
                                                        sourceSize: Qt.size(112, 72)
                                                        asynchronous: true
                                                        cache: false
                                                    }
                                                }
                                                Column {
                                                    Layout.fillWidth: true
                                                    Label {
                                                        width: parent.width
                                                        text: wpRow.modelData.split("/").pop()
                                                        font.pixelSize: Theme.fsS + 1
                                                        font.weight: wpRow.isCurrentWp ? Font.Bold : Font.Medium
                                                    }
                                                    Label {
                                                        width: parent.width
                                                        text: wpRow.hasExplicitPreset
                                                            ? ("Preset: " + (WidgetPresets.presets[wpRow.wpPresetId]?.name ?? "Default"))
                                                            : "Using Default preset"
                                                        font.pixelSize: Theme.fsS - 1
                                                        color: wpRow.hasExplicitPreset ? Theme.accent : Theme.subtext
                                                    }
                                                }
                                                Button {
                                                    text: wpRow.isCurrentWp ? "Active" : "Set Wallpaper"
                                                    primary: wpRow.isCurrentWp
                                                    implicitHeight: 26
                                                    onClicked: if (!wpRow.isCurrentWp) Wallpaper.apply(wpRow.modelData)
                                                }
                                            }

                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 4
                                                Repeater {
                                                    model: WidgetPresets.presetList
                                                    delegate: Chip {
                                                        required property var modelData
                                                        implicitHeight: 24
                                                        text: modelData.id === "default" ? "Default" : modelData.name
                                                        active: wpRow.wpPresetId === modelData.id
                                                        onClicked: { win.focusCanvas(); WidgetPresets.assignPresetToWallpaper(wpRow.modelData, modelData.id); }
                                                    }
                                                }
                                            }

                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 4
                                                Label {
                                                    height: 20
                                                    text: "Accent:"
                                                    font.pixelSize: Theme.fsS - 1
                                                    color: Theme.subtext
                                                }
                                                Chip {
                                                    implicitHeight: 20
                                                    text: "Default"
                                                    active: Wallpaper.isDefaultAccent(wpRow.modelData)
                                                    onClicked: { win.focusCanvas(); Wallpaper.setCustomAccent(wpRow.modelData, ""); }
                                                }
                                                Chip {
                                                    implicitHeight: 20
                                                    glyph: "\uf1fb"
                                                    text: "Extract"
                                                    active: Wallpaper.isExtractedAccent(wpRow.modelData)
                                                    onClicked: { win.focusCanvas(); Wallpaper.setCustomAccent(wpRow.modelData, "auto"); }
                                                }
                                                Repeater {
                                                    model: ["#7aa2f7", "#f7768e", "#9ece6a", "#e0af68", "#bb9af7", "#7dcfff", "#ff9e64", "#ebbcba"]
                                                    delegate: Rectangle {
                                                        required property string modelData
                                                        readonly property bool curSw: Wallpaper.manualAccentFor(wpRow.modelData).toLowerCase() === modelData.toLowerCase()
                                                        width: 18; height: 18; radius: 9
                                                        color: modelData
                                                        border.width: curSw ? 2 : 1
                                                        border.color: curSw ? Theme.text : Theme.border
                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: { win.focusCanvas(); Wallpaper.setCustomAccent(wpRow.modelData, modelData); }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // =========================================================================
                            // TAB 2: ADD WIDGETS
                            // =========================================================================
                            ColumnLayout {
                                Layout.fillWidth: true
                                visible: win.activeTab === "add"
                                spacing: 8

                                Label {
                                    text: "CLICK TO ADD WIDGET TO \"" + (WidgetPresets.editingPreset?.name ?? "Default").toUpperCase() + "\""
                                    color: Theme.accent
                                    font.pixelSize: Theme.fsS
                                    font.weight: Font.Bold
                                    font.letterSpacing: 0.8
                                }

                                Repeater {
                                    model: WidgetPresets.widgetTypes
                                    delegate: Rectangle {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        height: 58
                                        radius: Theme.radiusS + 2
                                        color: addCardMa.containsMouse ? Theme.surface3 : Theme.surface2
                                        border.width: 1
                                        border.color: addCardMa.containsMouse ? Theme.accent : Theme.border
                                        Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                        RowLayout {
                                            anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                                            spacing: 12
                                            Rectangle {
                                                width: 36; height: 36; radius: 10
                                                color: Theme.accentDim
                                                Icon { anchors.centerIn: parent; text: modelData.glyph; font.pixelSize: 15; tint: Theme.accent }
                                            }
                                            Column {
                                                Layout.fillWidth: true
                                                Label { text: modelData.label; font.weight: Font.DemiBold }
                                                Label { width: parent.width; text: modelData.desc; font.pixelSize: Theme.fsS - 1; color: Theme.subtext }
                                            }
                                            Icon { text: "\uf067"; font.pixelSize: 13; tint: Theme.accent }
                                        }
                                        MouseArea {
                                            id: addCardMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                WidgetPresets.addWidget(modelData.type);
                                                win.activeTab = "properties";
                                            }
                                        }
                                    }
                                }
                            }

                            // =========================================================================
                            // TAB 3: SELECTED WIDGET PROPERTIES
                            // =========================================================================
                            ColumnLayout {
                                Layout.fillWidth: true
                                visible: win.activeTab === "properties"
                                spacing: 10

                                // Interactive Layers & Widget Order Panel (Top row = Frontmost layer, Bottom row = Backmost layer)
                                RowLayout {
                                    Layout.fillWidth: true
                                    Label {
                                        Layout.fillWidth: true
                                        text: "LAYERS & WIDGET ORDER (" + WidgetPresets.editingWidgets.length + ")"
                                        color: Theme.accent
                                        font.pixelSize: Theme.fsS
                                        font.weight: Font.Bold
                                        font.letterSpacing: 0.8
                                    }
                                    Chip {
                                        implicitHeight: 24
                                        glyph: "\uf067"
                                        text: "Add Widget"
                                        onClicked: { win.focusCanvas(); win.activeTab = "add"; }
                                    }
                                }
                                Label {
                                    visible: WidgetPresets.editingWidgets.length > 1
                                    Layout.fillWidth: true
                                    text: "Top of list = Front layer · Drag rows or use arrows to change stacking order"
                                    font.pixelSize: Theme.fsS - 1
                                    color: Theme.subtext
                                }

                                Column {
                                    id: layersListCol
                                    Layout.fillWidth: true
                                    spacing: 4
                                    visible: WidgetPresets.editingWidgets.length > 0

                                    Repeater {
                                        model: win.visible && win.activeTab === "properties" ? WidgetPresets.editingWidgets.length : 0
                                        delegate: Rectangle {
                                            id: layerRow
                                            required property int index // displayIdx: 0 = topmost (Front), N-1 = bottommost (Back)
                                            readonly property int totalCount: WidgetPresets.editingWidgets.length
                                            readonly property int realIdx: totalCount - 1 - index
                                            readonly property var wData: (realIdx >= 0 && realIdx < totalCount) ? WidgetPresets.editingWidgets[realIdx] : null
                                            readonly property bool isSel: !!wData && WidgetPresets.selectedWidgetId === wData.id
                                            readonly property bool isDragged: win.layerDragFrom === index
                                            readonly property real stepH: 38
                                            readonly property real shiftY: {
                                                if (win.layerDragFrom < 0 || isDragged) return 0;
                                                if (win.layerDragFrom < win.layerDragTarget && index > win.layerDragFrom && index <= win.layerDragTarget) return -stepH;
                                                if (win.layerDragFrom > win.layerDragTarget && index >= win.layerDragTarget && index < win.layerDragFrom) return stepH;
                                                return 0;
                                            }

                                            width: layersListCol.width
                                            height: 34
                                            z: isDragged ? 20 : 1
                                            radius: Theme.radiusS + 1
                                            color: isSel ? Theme.accentDim : Theme.surface2
                                            border.width: isSel || isDragged ? 1.5 : 1
                                            border.color: isSel || isDragged ? Theme.accent : Theme.border
                                            transform: Translate {
                                                y: layerRow.isDragged ? win.layerDragOffsetY : layerRow.shiftY
                                                Behavior on y { enabled: !layerRow.isDragged; NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                                            }

                                            RowLayout {
                                                anchors { fill: parent; leftMargin: 8; rightMargin: 6 }
                                                spacing: 6

                                                Icon {
                                                    text: "\uf0c9"
                                                    font.pixelSize: 11
                                                    tint: layerDragMa.containsMouse || layerRow.isDragged ? Theme.accent : Theme.subtext
                                                }
                                                Rectangle {
                                                    height: 18
                                                    width: Math.max(28, lBadgeLbl.implicitWidth + 10)
                                                    radius: 5
                                                    color: layerRow.isSel ? Theme.accent : Theme.surface3
                                                    Label {
                                                        id: lBadgeLbl
                                                        anchors.centerIn: parent
                                                        text: layerRow.totalCount > 1 && layerRow.index === 0
                                                            ? ("L" + (layerRow.realIdx + 1) + "·Top")
                                                            : ("L" + (layerRow.realIdx + 1))
                                                        font.pixelSize: Theme.fsS - 2
                                                        font.weight: Font.Bold
                                                        color: layerRow.isSel ? Theme.onAccent : Theme.subtext
                                                    }
                                                }
                                                Icon {
                                                    text: layerRow.wData ? win.typeMeta(layerRow.wData.type).glyph : "\uf009"
                                                    font.pixelSize: 12
                                                    tint: layerRow.isSel ? Theme.accent : Theme.text
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: win.widgetSummary(layerRow.wData)
                                                        + ((layerRow.wData && layerRow.wData.name && String(layerRow.wData.name).trim() !== "")
                                                            ? (" · " + win.typeMeta(layerRow.wData.type).label)
                                                            : "")
                                                    font.pixelSize: Theme.fsS + 1
                                                    font.weight: layerRow.isSel ? Font.DemiBold : Font.Normal
                                                }
                                                IconButton {
                                                    glyph: "\uf044" // Rename widget
                                                    size: 22; iconSize: 9
                                                    onClicked: {
                                                        if (layerRow.wData) {
                                                            WidgetPresets.selectedWidgetId = layerRow.wData.id;
                                                            win.focusWidgetRename();
                                                        }
                                                    }
                                                }
                                                IconButton {
                                                    glyph: "\uf077" // Up in list = Bring Forward (higher realIdx)
                                                    size: 22; iconSize: 9
                                                    opacity: layerRow.index > 0 ? 1 : 0.3
                                                    onClicked: {
                                                        win.focusCanvas();
                                                        if (layerRow.wData && layerRow.index > 0) {
                                                            WidgetPresets.selectedWidgetId = layerRow.wData.id;
                                                            WidgetPresets.moveWidgetLayer(layerRow.wData.id, "forward");
                                                        }
                                                    }
                                                }
                                                IconButton {
                                                    glyph: "\uf078" // Down in list = Send Backward (lower realIdx)
                                                    size: 22; iconSize: 9
                                                    opacity: layerRow.index < layerRow.totalCount - 1 ? 1 : 0.3
                                                    onClicked: {
                                                        win.focusCanvas();
                                                        if (layerRow.wData && layerRow.index < layerRow.totalCount - 1) {
                                                            WidgetPresets.selectedWidgetId = layerRow.wData.id;
                                                            WidgetPresets.moveWidgetLayer(layerRow.wData.id, "backward");
                                                        }
                                                    }
                                                }
                                            }

                                            MouseArea {
                                                id: layerDragMa
                                                anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: parent.right; rightMargin: 84 }
                                                hoverEnabled: true
                                                cursorShape: layerRow.isDragged ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                                                property real pressY: 0
                                                property bool dragging: false

                                                onDoubleClicked: {
                                                    if (layerRow.wData) {
                                                        WidgetPresets.selectedWidgetId = layerRow.wData.id;
                                                        win.focusWidgetRename();
                                                    }
                                                }

                                                onPressed: m => {
                                                    win.focusCanvas();
                                                    if (layerRow.wData) WidgetPresets.selectedWidgetId = layerRow.wData.id;
                                                    pressY = m.y;
                                                    dragging = false;
                                                    tabScroll.interactive = false;
                                                }
                                                onPositionChanged: m => {
                                                    if (!pressed || layerRow.totalCount < 2) return;
                                                    const dy = m.y - pressY + (layerRow.isDragged ? win.layerDragOffsetY : 0);
                                                    if (!dragging && Math.abs(dy) > 4) {
                                                        dragging = true;
                                                        win.layerDragFrom = layerRow.index;
                                                        win.layerDragTarget = layerRow.index;
                                                    }
                                                    if (dragging && win.layerDragFrom === layerRow.index) {
                                                        const minDy = -layerRow.index * layerRow.stepH;
                                                        const maxDy = (layerRow.totalCount - 1 - layerRow.index) * layerRow.stepH;
                                                        const clampedDy = Math.max(minDy, Math.min(maxDy, dy));
                                                        win.layerDragOffsetY = clampedDy;
                                                        const slotOffset = Math.round(clampedDy / layerRow.stepH);
                                                        win.layerDragTarget = Math.max(0, Math.min(layerRow.totalCount - 1, layerRow.index + slotOffset));
                                                    }
                                                }
                                                onReleased: {
                                                    tabScroll.interactive = true;
                                                    if (dragging && win.layerDragFrom === layerRow.index) {
                                                        const total = layerRow.totalCount;
                                                        const fromReal = total - 1 - win.layerDragFrom;
                                                        const toReal = total - 1 - win.layerDragTarget;
                                                        win.layerDragFrom = -1;
                                                        win.layerDragTarget = -1;
                                                        win.layerDragOffsetY = 0;
                                                        WidgetPresets.reorderWidget(fromReal, toReal);
                                                    }
                                                    dragging = false;
                                                }
                                                onCanceled: {
                                                    tabScroll.interactive = true;
                                                    win.layerDragFrom = -1;
                                                    win.layerDragTarget = -1;
                                                    win.layerDragOffsetY = 0;
                                                    dragging = false;
                                                }
                                            }
                                        }
                                    }
                                }

                                // Empty state if no widget is selected
                                Rectangle {
                                    visible: !win.selWidget
                                    Layout.fillWidth: true
                                    height: 120
                                    radius: Theme.radiusS + 2
                                    color: Theme.surface2
                                    border.width: 1; border.color: Theme.border
                                    Column {
                                        anchors.centerIn: parent
                                        spacing: 8
                                        Icon { anchors.horizontalCenter: parent.horizontalCenter; text: "\uf245"; font.pixelSize: 22; tint: Theme.subtext }
                                        Label { anchors.horizontalCenter: parent.horizontalCenter; text: "Click any widget on the desktop to edit it"; color: Theme.subtext }
                                        Button {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: "Add a Widget"
                                            glyph: "\uf067"
                                            primary: true
                                            onClicked: win.activeTab = "add"
                                        }
                                    }
                                }

                                // Properties form when a widget is selected
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    visible: !!win.selWidget
                                    spacing: 10

                                    // Selected widget header: custom name editor & actions
                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: selHeaderCol.implicitHeight + 18
                                        radius: Theme.radiusS + 2
                                        color: Theme.surface2
                                        border.width: 1; border.color: Theme.border
                                        ColumnLayout {
                                            id: selHeaderCol
                                            anchors { fill: parent; margins: 9 }
                                            spacing: 6
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                Icon {
                                                    text: win.selWidget ? win.typeMeta(win.selWidget.type).glyph : "\uf009"
                                                    font.pixelSize: 15
                                                    tint: Theme.accent
                                                }
                                                Column {
                                                    Layout.fillWidth: true
                                                    Label {
                                                        width: parent.width
                                                        text: win.selWidget ? win.widgetSummary(win.selWidget) : ""
                                                        font.weight: Font.Bold
                                                    }
                                                    Label {
                                                        visible: !!(win.selWidget && win.selWidget.name && String(win.selWidget.name).trim() !== "")
                                                        width: parent.width
                                                        text: win.selWidget ? win.typeMeta(win.selWidget.type).label : ""
                                                        font.pixelSize: Theme.fsS - 1
                                                        color: Theme.subtext
                                                    }
                                                }
                                                Button {
                                                    text: "Duplicate"
                                                    glyph: "\uf24d"
                                                    implicitHeight: 28
                                                    onClicked: { win.focusCanvas(); if (win.selWidget) WidgetPresets.duplicateWidget(win.selWidget.id); }
                                                }
                                                Button {
                                                    text: "Delete"
                                                    glyph: "\uf1f8"
                                                    danger: true
                                                    implicitHeight: 28
                                                    onClicked: { win.focusCanvas(); if (win.selWidget) WidgetPresets.deleteWidget(win.selWidget.id); }
                                                }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 6
                                                TextField {
                                                    id: widgetNameField
                                                    Layout.fillWidth: true
                                                    height: 30
                                                    glyph: "\uf044"
                                                    placeholder: win.selWidget
                                                        ? ("Widget name (default: " + win.typeMeta(win.selWidget.type).label + ")…")
                                                        : "Widget name…"
                                                    text: win.selWidget?.name ?? ""
                                                    onEdited: win.patchSelected({ name: text }, "rename:" + (win.selWidget?.id ?? ""))
                                                    onAccepted: {
                                                        win.patchSelected({ name: text.trim() }, "");
                                                        win.focusCanvas();
                                                    }
                                                    input.onActiveFocusChanged: {
                                                        if (!input.activeFocus && win.selWidget && text !== text.trim()) {
                                                            win.patchSelected({ name: text.trim() }, "");
                                                        }
                                                    }
                                                }
                                                Chip {
                                                    visible: !!(win.selWidget && win.selWidget.name && String(win.selWidget.name).trim() !== "")
                                                    implicitHeight: 26
                                                    text: "Reset"
                                                    onClicked: {
                                                        win.patchSelected({ name: "" }, "");
                                                        win.focusCanvas();
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // ==================== Geometry & Layer Order (Keyboard Numeric Input + Steppers) ====================
                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: geomCol.implicitHeight + 20
                                        radius: Theme.radiusS + 2
                                        color: Theme.surface2
                                        border.width: 1; border.color: Theme.border

                                        ColumnLayout {
                                            id: geomCol
                                            anchors { fill: parent; margins: 10 }
                                            spacing: 8

                                            Label { text: "Position, Size, Rotation & Layer"; font.weight: Font.DemiBold; font.pixelSize: Theme.fsS + 1 }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: 2
                                                rowSpacing: 6
                                                columnSpacing: 10

                                                NumStepperField {
                                                    prefix: "X"
                                                    value: Math.round(win.selWidget?.x ?? 0)
                                                    minVal: 0
                                                    maxVal: Math.max(9999, Math.round(canvasLayer.width))
                                                    step: WidgetPresets.snapToGrid ? Math.max(1, WidgetPresets.gridSize) : 10
                                                    onCommitted: v => win.patchSelected({ x: v }, "")
                                                }
                                                NumStepperField {
                                                    prefix: "Y"
                                                    value: Math.round(win.selWidget?.y ?? 0)
                                                    minVal: 0
                                                    maxVal: Math.max(9999, Math.round(canvasLayer.height))
                                                    step: WidgetPresets.snapToGrid ? Math.max(1, WidgetPresets.gridSize) : 10
                                                    onCommitted: v => win.patchSelected({ y: v }, "")
                                                }
                                                NumStepperField {
                                                    prefix: "W"
                                                    value: Math.round(win.selWidget?.width ?? 300)
                                                    minVal: 96
                                                    maxVal: Math.max(9999, Math.round(canvasLayer.width))
                                                    step: WidgetPresets.snapToGrid ? Math.max(1, WidgetPresets.gridSize) : 10
                                                    onCommitted: v => win.patchSelected({ width: v }, "")
                                                }
                                                NumStepperField {
                                                    prefix: "H"
                                                    value: Math.round(win.selWidget?.height ?? 150)
                                                    minVal: 48
                                                    maxVal: Math.max(9999, Math.round(canvasLayer.height))
                                                    step: WidgetPresets.snapToGrid ? Math.max(1, WidgetPresets.gridSize) : 10
                                                    onCommitted: v => win.patchSelected({ height: v }, "")
                                                }
                                            }

                                            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.border }

                                            // Layer stacking order controls
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 5
                                                Label {
                                                    Layout.fillWidth: true
                                                    text: "Layer: " + (win.selLayerIndex + 1) + " of " + WidgetPresets.editingWidgets.length
                                                    font.pixelSize: Theme.fsS
                                                    color: Theme.subtext
                                                }
                                                Chip {
                                                    implicitHeight: 24
                                                    glyph: "\uf103"
                                                    text: "Back"
                                                    opacity: win.selLayerIndex > 0 ? 1 : 0.4
                                                    onClicked: { win.focusCanvas(); if (win.selWidget) WidgetPresets.moveWidgetLayer(win.selWidget.id, "back"); }
                                                }
                                                Chip {
                                                    implicitHeight: 24
                                                    glyph: "\uf107"
                                                    text: "-1"
                                                    opacity: win.selLayerIndex > 0 ? 1 : 0.4
                                                    onClicked: { win.focusCanvas(); if (win.selWidget) WidgetPresets.moveWidgetLayer(win.selWidget.id, "backward"); }
                                                }
                                                Chip {
                                                    implicitHeight: 24
                                                    glyph: "\uf106"
                                                    text: "+1"
                                                    opacity: win.selLayerIndex >= 0 && win.selLayerIndex < WidgetPresets.editingWidgets.length - 1 ? 1 : 0.4
                                                    onClicked: { win.focusCanvas(); if (win.selWidget) WidgetPresets.moveWidgetLayer(win.selWidget.id, "forward"); }
                                                }
                                                Chip {
                                                    implicitHeight: 24
                                                    glyph: "\uf102"
                                                    text: "Front"
                                                    opacity: win.selLayerIndex >= 0 && win.selLayerIndex < WidgetPresets.editingWidgets.length - 1 ? 1 : 0.4
                                                    onClicked: { win.focusCanvas(); if (win.selWidget) WidgetPresets.moveWidgetLayer(win.selWidget.id, "front"); }
                                                }
                                            }

                                            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.border }

                                            // Rotation controls (slider + direct degree input; supports float angles when Snap is off)
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 6
                                                Label {
                                                    text: "Rot"
                                                    font.pixelSize: Theme.fsS
                                                    color: Theme.subtext
                                                    font.weight: Font.DemiBold
                                                }
                                                IconButton {
                                                    glyph: "\uf0e2"; size: 24; iconSize: 10
                                                    onClicked: {
                                                        win.focusCanvas();
                                                        win.patchSelected({ rotation: win.wrapAngle((win.selWidget?.rotation ?? 0) - 15) }, "");
                                                    }
                                                }
                                                Slider {
                                                    Layout.fillWidth: true
                                                    value: (win.selWidget?.rotation ?? 0) + 180
                                                    max: 360
                                                    onMoved: v => {
                                                        const raw = v - 180;
                                                        const nextRot = WidgetPresets.snapToGrid ? Math.round(raw) : (Math.round(raw * 100) / 100);
                                                        win.patchSelected({ rotation: nextRot });
                                                    }
                                                }
                                                IconButton {
                                                    glyph: "\uf01e"; size: 24; iconSize: 10
                                                    onClicked: {
                                                        win.focusCanvas();
                                                        win.patchSelected({ rotation: win.wrapAngle((win.selWidget?.rotation ?? 0) + 15) }, "");
                                                    }
                                                }
                                                NumStepperField {
                                                    Layout.fillWidth: false
                                                    Layout.preferredWidth: 124
                                                    prefix: ""
                                                    suffix: "°"
                                                    allowFloat: !WidgetPresets.snapToGrid
                                                    value: WidgetPresets.snapToGrid
                                                        ? Math.round(win.selWidget?.rotation ?? 0)
                                                        : (Math.round((win.selWidget?.rotation ?? 0) * 100) / 100)
                                                    minVal: -180
                                                    maxVal: 180
                                                    step: WidgetPresets.snapToGrid ? 5 : 0.5
                                                    fineStep: WidgetPresets.snapToGrid ? 1 : 0.1
                                                    onCommitted: v => win.patchSelected({ rotation: v }, "")
                                                }
                                            }

                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 5
                                                Repeater {
                                                    model: [-90, -45, -15, 0, 15, 45, 90, 180]
                                                    delegate: Chip {
                                                        required property int modelData
                                                        implicitHeight: 24
                                                        text: (modelData > 0 ? "+" : "") + modelData + "°"
                                                        active: Math.abs((win.selWidget?.rotation ?? 0) - modelData) < 0.005
                                                        onClicked: { win.focusCanvas(); win.patchSelected({ rotation: modelData }, ""); }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // ==================== Widget Color & Card Appearance ====================
                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: colorCol.implicitHeight + 20
                                        radius: Theme.radiusS + 2
                                        color: Theme.surface2
                                        border.width: 1; border.color: Theme.border

                                        ColumnLayout {
                                            id: colorCol
                                            anchors { fill: parent; margins: 10 }
                                            spacing: 8

                                            Label { text: "Widget Color & Card Style"; font.weight: Font.DemiBold; font.pixelSize: Theme.fsS + 1 }

                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 6
                                                Repeater {
                                                    model: WidgetPresets.colorSwatches
                                                    delegate: Rectangle {
                                                        required property string modelData
                                                        readonly property bool isDefaultAccent: modelData === ""
                                                        readonly property bool active: (win.selWidget?.customColor ?? "") === modelData
                                                        width: isDefaultAccent ? 76 : 26
                                                        height: 26
                                                        radius: 13
                                                        color: isDefaultAccent ? Theme.accent : modelData
                                                        border.width: active ? 2.5 : 1
                                                        border.color: active ? Theme.text : Theme.border

                                                        Label {
                                                            visible: isDefaultAccent
                                                            anchors.centerIn: parent
                                                            text: "Accent"
                                                            font.pixelSize: Theme.fsS - 1
                                                            font.weight: Font.Bold
                                                            color: Theme.onAccent
                                                        }
                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: win.patchSelected({ customColor: modelData })
                                                        }
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                TextField {
                                                    id: customHexField
                                                    Layout.fillWidth: true
                                                    height: 32
                                                    placeholder: "Custom hex (#7aa2f7) or empty for Accent"
                                                    text: win.selWidget?.customColor ?? ""
                                                    onAccepted: {
                                                        const v = text.trim();
                                                        if (v === "" || /^#[0-9a-fA-F]{6}$/.test(v))
                                                            win.patchSelected({ customColor: v });
                                                    }
                                                }
                                                Button {
                                                    text: "Set Hex"
                                                    implicitHeight: 30
                                                    onClicked: {
                                                        const v = customHexField.text.trim();
                                                        if (v === "" || /^#[0-9a-fA-F]{6}$/.test(v))
                                                            win.patchSelected({ customColor: v });
                                                    }
                                                }
                                            }

                                            Button {
                                                Layout.fillWidth: true
                                                text: "Apply This Color to All Widgets in Preset"
                                                glyph: "\uf1fc"
                                                implicitHeight: 28
                                                onClicked: WidgetPresets.applyColorToPreset(WidgetPresets.editingPresetId, win.selWidget?.customColor ?? "")
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Show card background"; font.pixelSize: Theme.fsS + 1 }
                                                Toggle {
                                                    checked: win.selWidget?.showBg !== false
                                                    onToggled: v => win.patchSelected({ showBg: v })
                                                }
                                            }

                                            RowLayout {
                                                visible: win.selWidget?.showBg !== false
                                                Layout.fillWidth: true
                                                spacing: 8
                                                Label {
                                                    text: "Card opacity: " + ((win.selWidget?.bgOpacity ?? -1) < 0 ? "Theme" : Math.round((win.selWidget?.bgOpacity ?? 0.8) * 100) + "%")
                                                    font.pixelSize: Theme.fsS
                                                    color: Theme.subtext
                                                    Layout.preferredWidth: 120
                                                }
                                                Slider {
                                                    Layout.fillWidth: true
                                                    value: (win.selWidget?.bgOpacity ?? -1) < 0 ? Config.o.widgetsOpacity : (win.selWidget?.bgOpacity ?? 0.8)
                                                    max: 1.0
                                                    onMoved: v => win.patchSelected({ bgOpacity: Math.round(v * 100) / 100 })
                                                }
                                                Chip {
                                                    visible: (win.selWidget?.bgOpacity ?? -1) >= 0
                                                    text: "Auto"
                                                    implicitHeight: 22
                                                    onClicked: win.patchSelected({ bgOpacity: -1 })
                                                }
                                            }

                                            RowLayout {
                                                visible: (win.selWidget?.showBg !== false || win.selWidget?.type === "image")
                                                    && !((win.selWidget?.type === "analog-clock" || win.selWidget?.type === "image") && win.selWidget?.circularCard === true)
                                                Layout.fillWidth: true
                                                spacing: 8
                                                Label {
                                                    text: "Corner radius: " + ((win.selWidget?.cornerRadius ?? -1) < 0 ? "Theme" : Math.round(win.selWidget?.cornerRadius ?? 0) + "px")
                                                    font.pixelSize: Theme.fsS
                                                    color: Theme.subtext
                                                    Layout.preferredWidth: 120
                                                }
                                                Slider {
                                                    Layout.fillWidth: true
                                                    value: (win.selWidget?.cornerRadius ?? -1) < 0 ? Theme.radiusL : (win.selWidget?.cornerRadius ?? 0)
                                                    max: 120
                                                    onMoved: v => win.patchSelected({ cornerRadius: Math.round(v) })
                                                }
                                                Chip {
                                                    visible: (win.selWidget?.cornerRadius ?? -1) >= 0
                                                    text: "Theme"
                                                    implicitHeight: 22
                                                    onClicked: win.patchSelected({ cornerRadius: -1 })
                                                }
                                            }
                                        }
                                    }

                                    // ==================== TYPE-SPECIFIC PROPERTIES ====================

                                    // 1. DIGITAL CLOCK
                                    Rectangle {
                                        visible: win.selWidget?.type === "digital-clock"
                                        Layout.fillWidth: true
                                        implicitHeight: dClockCol.implicitHeight + 20
                                        radius: Theme.radiusS + 2
                                        color: Theme.surface2
                                        border.width: 1; border.color: Theme.border

                                        ColumnLayout {
                                            id: dClockCol
                                            anchors { fill: parent; margins: 10 }
                                            spacing: 8

                                            Label { text: "Digital Clock Settings"; font.weight: Font.DemiBold; font.pixelSize: Theme.fsS + 1 }

                                            Label { text: "Custom Time Format String (Qt format, e.g. HH:mm:ss, h:mm ap)"; font.pixelSize: Theme.fsS; color: Theme.subtext }
                                            TextField {
                                                Layout.fillWidth: true
                                                height: 34
                                                placeholder: "HH:mm"
                                                text: win.selWidget?.timeFormat ?? "HH:mm"
                                                onEdited: win.patchSelected({ timeFormat: text })
                                                onAccepted: win.patchSelected({ timeFormat: text })
                                            }
                                            Flow {
                                                Layout.fillWidth: true; spacing: 6
                                                Repeater {
                                                    model: ["HH:mm", "HH:mm:ss", "h:mm ap", "h:mm:ss ap", "hh:mm"]
                                                    delegate: Chip {
                                                        required property string modelData
                                                        implicitHeight: 24
                                                        text: modelData
                                                        active: (win.selWidget?.timeFormat ?? "") === modelData
                                                        onClicked: win.patchSelected({ timeFormat: modelData })
                                                    }
                                                }
                                            }

                                            // Time Text Color
                                            Label { text: "Time Text Color"; font.pixelSize: Theme.fsS; color: Theme.subtext }
                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 5
                                                Chip {
                                                    implicitHeight: 24
                                                    text: "Theme Text"
                                                    active: (win.selWidget?.timeColor ?? "") === ""
                                                    onClicked: win.patchSelected({ timeColor: "" })
                                                }
                                                Chip {
                                                    implicitHeight: 24
                                                    text: "Widget / Accent"
                                                    active: (win.selWidget?.timeColor ?? "") === "accent"
                                                    onClicked: win.patchSelected({ timeColor: "accent" })
                                                }
                                                Chip {
                                                    implicitHeight: 24
                                                    text: "Subtext"
                                                    active: (win.selWidget?.timeColor ?? "") === "subtext"
                                                    onClicked: win.patchSelected({ timeColor: "subtext" })
                                                }
                                                Repeater {
                                                    model: WidgetPresets.colorSwatches.filter(c => c !== "")
                                                    delegate: Rectangle {
                                                        required property string modelData
                                                        readonly property bool active: (win.selWidget?.timeColor ?? "") === modelData
                                                        width: 24; height: 24; radius: 12
                                                        color: modelData
                                                        border.width: active ? 2.5 : 1
                                                        border.color: active ? Theme.text : Theme.border
                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: win.patchSelected({ timeColor: modelData })
                                                        }
                                                    }
                                                }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 6
                                                TextField {
                                                    id: timeHexInput
                                                    Layout.fillWidth: true
                                                    height: 30
                                                    placeholder: "Custom time hex (#ffffff)…"
                                                    text: /^#[0-9a-fA-F]{6}$/.test(win.selWidget?.timeColor ?? "") ? (win.selWidget?.timeColor ?? "") : ""
                                                    onAccepted: {
                                                        const v = text.trim();
                                                        if (v === "" || /^#[0-9a-fA-F]{6}$/.test(v))
                                                            win.patchSelected({ timeColor: v });
                                                    }
                                                }
                                                Button {
                                                    text: "Set"
                                                    implicitHeight: 28
                                                    onClicked: {
                                                        const v = timeHexInput.text.trim();
                                                        if (v === "" || /^#[0-9a-fA-F]{6}$/.test(v))
                                                            win.patchSelected({ timeColor: v });
                                                    }
                                                }
                                            }

                                            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.border }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Show Date"; font.pixelSize: Theme.fsS + 1 }
                                                Toggle {
                                                    checked: win.selWidget?.showDate !== false
                                                    onToggled: v => win.patchSelected({ showDate: v })
                                                }
                                            }

                                            Label {
                                                visible: win.selWidget?.showDate !== false
                                                text: "Custom Date Format String (e.g. dddd, d MMMM or yyyy-MM-dd)"
                                                font.pixelSize: Theme.fsS; color: Theme.subtext
                                            }
                                            TextField {
                                                visible: win.selWidget?.showDate !== false
                                                Layout.fillWidth: true
                                                height: 34
                                                placeholder: "dddd, d MMMM"
                                                text: win.selWidget?.dateFormat ?? "dddd, d MMMM"
                                                onEdited: win.patchSelected({ dateFormat: text })
                                                onAccepted: win.patchSelected({ dateFormat: text })
                                            }
                                            Flow {
                                                visible: win.selWidget?.showDate !== false
                                                Layout.fillWidth: true; spacing: 6
                                                Repeater {
                                                    model: ["dddd, d MMMM", "ddd, MMM d, yyyy", "yyyy-MM-dd", "d MMMM yyyy", "dddd · dd/MM/yyyy"]
                                                    delegate: Chip {
                                                        required property string modelData
                                                        implicitHeight: 24
                                                        text: modelData
                                                        active: (win.selWidget?.dateFormat ?? "") === modelData
                                                        onClicked: win.patchSelected({ dateFormat: modelData })
                                                    }
                                                }
                                            }

                                            // Date Text Color
                                            Label {
                                                visible: win.selWidget?.showDate !== false
                                                text: "Date Text Color"
                                                font.pixelSize: Theme.fsS; color: Theme.subtext
                                            }
                                            Flow {
                                                visible: win.selWidget?.showDate !== false
                                                Layout.fillWidth: true
                                                spacing: 5
                                                Chip {
                                                    implicitHeight: 24
                                                    text: "Widget / Accent"
                                                    active: (win.selWidget?.dateColor ?? "") === ""
                                                    onClicked: win.patchSelected({ dateColor: "" })
                                                }
                                                Chip {
                                                    implicitHeight: 24
                                                    text: "Theme Text"
                                                    active: (win.selWidget?.dateColor ?? "") === "text"
                                                    onClicked: win.patchSelected({ dateColor: "text" })
                                                }
                                                Chip {
                                                    implicitHeight: 24
                                                    text: "Subtext"
                                                    active: (win.selWidget?.dateColor ?? "") === "subtext"
                                                    onClicked: win.patchSelected({ dateColor: "subtext" })
                                                }
                                                Repeater {
                                                    model: WidgetPresets.colorSwatches.filter(c => c !== "")
                                                    delegate: Rectangle {
                                                        required property string modelData
                                                        readonly property bool active: (win.selWidget?.dateColor ?? "") === modelData
                                                        width: 24; height: 24; radius: 12
                                                        color: modelData
                                                        border.width: active ? 2.5 : 1
                                                        border.color: active ? Theme.text : Theme.border
                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: win.patchSelected({ dateColor: modelData })
                                                        }
                                                    }
                                                }
                                            }
                                            RowLayout {
                                                visible: win.selWidget?.showDate !== false
                                                Layout.fillWidth: true
                                                spacing: 6
                                                TextField {
                                                    id: dateHexInput
                                                    Layout.fillWidth: true
                                                    height: 30
                                                    placeholder: "Custom date hex (#7aa2f7)…"
                                                    text: /^#[0-9a-fA-F]{6}$/.test(win.selWidget?.dateColor ?? "") ? (win.selWidget?.dateColor ?? "") : ""
                                                    onAccepted: {
                                                        const v = text.trim();
                                                        if (v === "" || /^#[0-9a-fA-F]{6}$/.test(v))
                                                            win.patchSelected({ dateColor: v });
                                                    }
                                                }
                                                Button {
                                                    text: "Set"
                                                    implicitHeight: 28
                                                    onClicked: {
                                                        const v = dateHexInput.text.trim();
                                                        if (v === "" || /^#[0-9a-fA-F]{6}$/.test(v))
                                                            win.patchSelected({ dateColor: v });
                                                    }
                                                }
                                            }

                                            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.border }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { text: "Time Size (" + (win.selWidget?.timeSize ?? 64) + "px)"; font.pixelSize: Theme.fsS; Layout.preferredWidth: 120 }
                                                Slider {
                                                    Layout.fillWidth: true
                                                    value: (win.selWidget?.timeSize ?? 64) - 24
                                                    max: 96
                                                    onMoved: v => win.patchSelected({ timeSize: Math.round(v + 24) })
                                                }
                                            }
                                            RowLayout {
                                                visible: win.selWidget?.showDate !== false
                                                Layout.fillWidth: true
                                                Label { text: "Date Size (" + (win.selWidget?.dateSize ?? 15) + "px)"; font.pixelSize: Theme.fsS; Layout.preferredWidth: 120 }
                                                Slider {
                                                    Layout.fillWidth: true
                                                    value: (win.selWidget?.dateSize ?? 15) - 10
                                                    max: 26
                                                    onMoved: v => win.patchSelected({ dateSize: Math.round(v + 10) })
                                                }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Alignment"; font.pixelSize: Theme.fsS + 1 }
                                                Segmented {
                                                    options: [
                                                        { label: "Left", value: "left" },
                                                        { label: "Center", value: "center" },
                                                        { label: "Right", value: "right" }
                                                    ]
                                                    current: win.selWidget?.align ?? "center"
                                                    onPicked: v => win.patchSelected({ align: v })
                                                }
                                            }
                                        }
                                    }

                                    // 2. ANALOG CLOCK
                                    Rectangle {
                                        visible: win.selWidget?.type === "analog-clock"
                                        Layout.fillWidth: true
                                        implicitHeight: aClockCol.implicitHeight + 20
                                        radius: Theme.radiusS + 2
                                        color: Theme.surface2
                                        border.width: 1; border.color: Theme.border

                                        ColumnLayout {
                                            id: aClockCol
                                            anchors { fill: parent; margins: 10 }
                                            spacing: 8
                                            Label { text: "Analog Clock Settings"; font.weight: Font.DemiBold; font.pixelSize: Theme.fsS + 1 }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Background Card Shape" }
                                                Segmented {
                                                    options: [
                                                        { label: "Rounded", value: false },
                                                        { label: "Circular", value: true }
                                                    ]
                                                    current: win.selWidget?.circularCard === true
                                                    onPicked: v => win.patchSelected({ circularCard: v })
                                                }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Show Second Hand" }
                                                Toggle { checked: win.selWidget?.showSeconds !== false; onToggled: v => win.patchSelected({ showSeconds: v }) }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Show Hour Numbers (1–12)" }
                                                Toggle { checked: win.selWidget?.showNumbers !== false; onToggled: v => win.patchSelected({ showNumbers: v }) }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Show Dial Ticks" }
                                                Toggle { checked: win.selWidget?.showTicks !== false; onToggled: v => win.patchSelected({ showTicks: v }) }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Show Date on Dial" }
                                                Toggle { checked: win.selWidget?.showDate !== false; onToggled: v => win.patchSelected({ showDate: v }) }
                                            }
                                        }
                                    }

                                    // 3. WEATHER
                                    Rectangle {
                                        visible: win.selWidget?.type === "weather"
                                        Layout.fillWidth: true
                                        implicitHeight: weatherCol.implicitHeight + 20
                                        radius: Theme.radiusS + 2
                                        color: Theme.surface2
                                        border.width: 1; border.color: Theme.border

                                        ColumnLayout {
                                            id: weatherCol
                                            anchors { fill: parent; margins: 10 }
                                            spacing: 8
                                            Label { text: "Weather Settings"; font.weight: Font.DemiBold; font.pixelSize: Theme.fsS + 1 }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Show Multi-Day Forecast" }
                                                Toggle { checked: win.selWidget?.showForecast !== false; onToggled: v => win.patchSelected({ showForecast: v }) }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Show Humidity & Wind" }
                                                Toggle { checked: win.selWidget?.showDetails !== false; onToggled: v => win.patchSelected({ showDetails: v }) }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Use Fahrenheit (°F)" }
                                                Toggle { checked: Config.o.weatherFahrenheit; onToggled: v => Config.o.weatherFahrenheit = v }
                                            }
                                            Label { text: "City (empty = auto-detect)"; font.pixelSize: Theme.fsS; color: Theme.subtext }
                                            TextField {
                                                Layout.fillWidth: true
                                                height: 34
                                                placeholder: "Auto-detect location…"
                                                text: Config.o.weatherCity
                                                onAccepted: Config.o.weatherCity = text
                                            }
                                        }
                                    }

                                    // 4. SYSTEM MONITOR
                                    Rectangle {
                                        visible: win.selWidget?.type === "system"
                                        Layout.fillWidth: true
                                        implicitHeight: sysCol.implicitHeight + 20
                                        radius: Theme.radiusS + 2
                                        color: Theme.surface2
                                        border.width: 1; border.color: Theme.border

                                        ColumnLayout {
                                            id: sysCol
                                            anchors { fill: parent; margins: 10 }
                                            spacing: 8
                                            Label { text: "System Monitor Sections"; font.weight: Font.DemiBold; font.pixelSize: Theme.fsS + 1 }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Show CPU Usage" }
                                                Toggle { checked: win.selWidget?.showCpu !== false; onToggled: v => win.patchSelected({ showCpu: v }) }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Show RAM Usage" }
                                                Toggle { checked: win.selWidget?.showRam !== false; onToggled: v => win.patchSelected({ showRam: v }) }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Show Disk Usage" }
                                                Toggle { checked: win.selWidget?.showDisk !== false; onToggled: v => win.patchSelected({ showDisk: v }) }
                                            }
                                        }
                                    }

                                    // 5. MEDIA PLAYER
                                    Rectangle {
                                        visible: win.selWidget?.type === "media"
                                        Layout.fillWidth: true
                                        implicitHeight: mediaCol.implicitHeight + 20
                                        radius: Theme.radiusS + 2
                                        color: Theme.surface2
                                        border.width: 1; border.color: Theme.border

                                        ColumnLayout {
                                            id: mediaCol
                                            anchors { fill: parent; margins: 10 }
                                            spacing: 8
                                            Label { text: "Media Player Settings"; font.weight: Font.DemiBold; font.pixelSize: Theme.fsS + 1 }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Show Album Art" }
                                                Toggle { checked: win.selWidget?.showArt !== false; onToggled: v => win.patchSelected({ showArt: v }) }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Show Seek Bar" }
                                                Toggle { checked: win.selWidget?.showSeek !== false; onToggled: v => win.patchSelected({ showSeek: v }) }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Show Player Volume Slider" }
                                                Toggle { checked: win.selWidget?.showVolume !== false; onToggled: v => win.patchSelected({ showVolume: v }) }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Show Multi-Player Switcher" }
                                                Toggle { checked: win.selWidget?.showPlayerSelector !== false; onToggled: v => win.patchSelected({ showPlayerSelector: v }) }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Hide Widget When Idle" }
                                                Toggle { checked: win.selWidget?.hideWhenIdle === true; onToggled: v => win.patchSelected({ hideWhenIdle: v }) }
                                            }
                                            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.border }
                                            RowLayout {
                                                visible: win.selWidget?.showVolume !== false
                                                Layout.fillWidth: true
                                                spacing: 8
                                                Label {
                                                    readonly property int baseVolStep: Config.o.widgetMediaOverrideScroll ? (Config.o.widgetMediaVolumeStep || 3) : (Config.o.sliderScrollStep || 3)
                                                    text: "Volume scroll: " + ((win.selWidget?.volumeScrollStep ?? -1) <= 0 ? ("Global (" + baseVolStep + "%)") : (win.selWidget.volumeScrollStep + "%"))
                                                    font.pixelSize: Theme.fsS
                                                    color: Theme.subtext
                                                    Layout.preferredWidth: 138
                                                }
                                                Slider {
                                                    Layout.fillWidth: true
                                                    readonly property int baseVolStep: Config.o.widgetMediaOverrideScroll ? (Config.o.widgetMediaVolumeStep || 3) : (Config.o.sliderScrollStep || 3)
                                                    value: ((win.selWidget?.volumeScrollStep ?? -1) <= 0 ? baseVolStep : win.selWidget.volumeScrollStep) - 1
                                                    max: 24
                                                    onMoved: v => win.patchSelected({ volumeScrollStep: Math.max(1, Math.round(v + 1)) })
                                                }
                                                Chip {
                                                    visible: (win.selWidget?.volumeScrollStep ?? -1) > 0
                                                    text: "Global"
                                                    implicitHeight: 22
                                                    onClicked: win.patchSelected({ volumeScrollStep: -1 })
                                                }
                                            }
                                            RowLayout {
                                                visible: win.selWidget?.showSeek !== false
                                                Layout.fillWidth: true
                                                spacing: 8
                                                Label {
                                                    readonly property int baseSeekStep: Config.o.widgetMediaOverrideScroll ? (Config.o.widgetMediaSeekStep || 5) : (Config.o.mediaSeekStep || 5)
                                                    text: "Seek scroll: " + ((win.selWidget?.seekScrollStep ?? -1) <= 0 ? ("Global (" + baseSeekStep + "s)") : (win.selWidget.seekScrollStep + "s"))
                                                    font.pixelSize: Theme.fsS
                                                    color: Theme.subtext
                                                    Layout.preferredWidth: 138
                                                }
                                                Slider {
                                                    Layout.fillWidth: true
                                                    readonly property int baseSeekStep: Config.o.widgetMediaOverrideScroll ? (Config.o.widgetMediaSeekStep || 5) : (Config.o.mediaSeekStep || 5)
                                                    value: ((win.selWidget?.seekScrollStep ?? -1) <= 0 ? baseSeekStep : win.selWidget.seekScrollStep) - 1
                                                    max: 59
                                                    onMoved: v => win.patchSelected({ seekScrollStep: Math.max(1, Math.round(v + 1)) })
                                                }
                                                Chip {
                                                    visible: (win.selWidget?.seekScrollStep ?? -1) > 0
                                                    text: "Global"
                                                    implicitHeight: 22
                                                    onClicked: win.patchSelected({ seekScrollStep: -1 })
                                                }
                                            }
                                        }
                                    }

                                    // 6. AUDIO VISUALIZER
                                    Rectangle {
                                        visible: win.selWidget?.type === "visualizer"
                                        Layout.fillWidth: true
                                        implicitHeight: visCol.implicitHeight + 20
                                        radius: Theme.radiusS + 2
                                        color: Theme.surface2
                                        border.width: 1; border.color: Theme.border

                                        ColumnLayout {
                                            id: visCol
                                            anchors { fill: parent; margins: 10 }
                                            spacing: 8
                                            Label { text: "Audio Visualizer Settings"; font.weight: Font.DemiBold; font.pixelSize: Theme.fsS + 1 }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Style" }
                                                Segmented {
                                                    options: [
                                                        { label: "Bars", value: "bars" },
                                                        { label: "Waves", value: "waves" }
                                                    ]
                                                    current: win.selWidget?.mode ?? "bars"
                                                    onPicked: v => win.patchSelected({ mode: v })
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Geometry / Shape" }
                                                Segmented {
                                                    options: [
                                                        { label: "Straight", value: "straight" },
                                                        { label: "Circular", value: "circular" }
                                                    ]
                                                    current: win.selWidget?.shape ?? "straight"
                                                    onPicked: v => win.patchSelected({ shape: v })
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { text: "Bands (" + (win.selWidget?.barCount ?? 32) + ")"; font.pixelSize: Theme.fsS; Layout.preferredWidth: 100 }
                                                Slider {
                                                    Layout.fillWidth: true
                                                    value: (win.selWidget?.barCount ?? 32) - 8
                                                    max: 56
                                                    onMoved: v => win.patchSelected({ barCount: Math.round(v + 8) })
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { text: "Gain (" + Number(win.selWidget?.sensitivity ?? 1.0).toFixed(1) + "×)"; font.pixelSize: Theme.fsS; Layout.preferredWidth: 100 }
                                                Slider {
                                                    Layout.fillWidth: true
                                                    value: (win.selWidget?.sensitivity ?? 1.0) - 0.3
                                                    max: 2.7
                                                    onMoved: v => win.patchSelected({ sensitivity: Math.round((v + 0.3) * 10) / 10 })
                                                }
                                            }

                                            RowLayout {
                                                visible: (win.selWidget?.mode ?? "bars") === "bars" && (win.selWidget?.shape ?? "straight") === "straight"
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Mirror Bars Vertically" }
                                                Toggle { checked: win.selWidget?.mirror === true; onToggled: v => win.patchSelected({ mirror: v }) }
                                            }

                                            RowLayout {
                                                visible: (win.selWidget?.mode ?? "bars") === "waves"
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Fill Wave Area" }
                                                Toggle { checked: win.selWidget?.fillWave !== false; onToggled: v => win.patchSelected({ fillWave: v }) }
                                            }
                                        }
                                    }

                                    // 7. AUDIO MIXER (Every section toggleable)
                                    Rectangle {
                                        visible: win.selWidget?.type === "audio-mixer"
                                        Layout.fillWidth: true
                                        implicitHeight: mixerCol.implicitHeight + 20
                                        radius: Theme.radiusS + 2
                                        color: Theme.surface2
                                        border.width: 1; border.color: Theme.border

                                        ColumnLayout {
                                            id: mixerCol
                                            anchors { fill: parent; margins: 10 }
                                            spacing: 8
                                            Label { text: "Audio Mixer Sections (Toggleable)"; font.weight: Font.DemiBold; font.pixelSize: Theme.fsS + 1 }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Master Output Volume" }
                                                Toggle { checked: win.selWidget?.showMaster !== false; onToggled: v => win.patchSelected({ showMaster: v }) }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Microphone Input Volume" }
                                                Toggle { checked: win.selWidget?.showMic !== false; onToggled: v => win.patchSelected({ showMic: v }) }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Output Devices & Volumes" }
                                                Toggle { checked: win.selWidget?.showOutputDevices !== false; onToggled: v => win.patchSelected({ showOutputDevices: v }) }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Input Devices & Volumes" }
                                                Toggle { checked: win.selWidget?.showInputDevices === true; onToggled: v => win.patchSelected({ showInputDevices: v }) }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Application Stream Volumes" }
                                                Toggle { checked: win.selWidget?.showApps !== false; onToggled: v => win.patchSelected({ showApps: v }) }
                                            }
                                        }
                                    }

                                    // 8. CALENDAR
                                    Rectangle {
                                        visible: win.selWidget?.type === "calendar"
                                        Layout.fillWidth: true
                                        implicitHeight: calCol.implicitHeight + 20
                                        radius: Theme.radiusS + 2
                                        color: Theme.surface2
                                        border.width: 1; border.color: Theme.border

                                        ColumnLayout {
                                            id: calCol
                                            anchors { fill: parent; margins: 10 }
                                            spacing: 8
                                            Label { text: "Calendar Settings"; font.weight: Font.DemiBold; font.pixelSize: Theme.fsS + 1 }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Show Month Navigation Header" }
                                                Toggle { checked: win.selWidget?.showHeader !== false; onToggled: v => win.patchSelected({ showHeader: v }) }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Show Weekday Row" }
                                                Toggle { checked: win.selWidget?.showWeekdays !== false; onToggled: v => win.patchSelected({ showWeekdays: v }) }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Start Week on Monday" }
                                                Toggle { checked: win.selWidget?.firstDayMonday !== false; onToggled: v => win.patchSelected({ firstDayMonday: v }) }
                                            }
                                        }
                                    }

                                    // 9. COMMAND BUTTON (with categorized example commands)
                                    Rectangle {
                                        visible: win.selWidget?.type === "button"
                                        Layout.fillWidth: true
                                        implicitHeight: btnCol.implicitHeight + 20
                                        radius: Theme.radiusS + 2
                                        color: Theme.surface2
                                        border.width: 1; border.color: Theme.border

                                        ColumnLayout {
                                            id: btnCol
                                            anchors { fill: parent; margins: 10 }
                                            spacing: 8
                                            Label { text: "Command Button Settings"; font.weight: Font.DemiBold; font.pixelSize: Theme.fsS + 1 }

                                            Label { text: "Button Label"; font.pixelSize: Theme.fsS; color: Theme.subtext }
                                            TextField {
                                                Layout.fillWidth: true
                                                height: 34
                                                placeholder: "Launcher"
                                                text: win.selWidget?.label ?? ""
                                                onEdited: win.patchSelected({ label: text })
                                                onAccepted: win.patchSelected({ label: text })
                                            }

                                            Label { text: "Sublabel (optional)"; font.pixelSize: Theme.fsS; color: Theme.subtext }
                                            TextField {
                                                Layout.fillWidth: true
                                                height: 32
                                                placeholder: "Optional secondary text…"
                                                text: win.selWidget?.sublabel ?? ""
                                                onEdited: win.patchSelected({ sublabel: text })
                                                onAccepted: win.patchSelected({ sublabel: text })
                                            }

                                            Label { text: "Command Executed on Click"; font.pixelSize: Theme.fsS; color: Theme.subtext }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 6
                                                TextField {
                                                    Layout.fillWidth: true
                                                    height: 34
                                                    placeholder: "Shell command…"
                                                    text: win.selWidget?.command ?? ""
                                                    onEdited: win.patchSelected({ command: text })
                                                    onAccepted: win.patchSelected({ command: text })
                                                }
                                                Button {
                                                    text: "Test"
                                                    glyph: "\uf04b"
                                                    implicitHeight: 32
                                                    onClicked: {
                                                        const cmd = (win.selWidget?.command ?? "").trim();
                                                        if (cmd) Quickshell.execDetached(["sh", "-c", cmd]);
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Button Layout" }
                                                Segmented {
                                                    options: [
                                                        { label: "Row", value: "horizontal" },
                                                        { label: "Stack", value: "vertical" },
                                                        { label: "Icon", value: "icon-only" }
                                                    ]
                                                    current: win.selWidget?.layout ?? "horizontal"
                                                    onPicked: v => win.patchSelected({ layout: v, showLabel: v !== "icon-only" })
                                                }
                                            }

                                            Label { text: "Icon Glyph"; font.pixelSize: Theme.fsS; color: Theme.subtext }
                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 5
                                                Repeater {
                                                    model: WidgetPresets.iconChoices
                                                    delegate: Rectangle {
                                                        required property string modelData
                                                        readonly property bool cur: (win.selWidget?.glyph ?? "") === modelData
                                                        width: 30; height: 30; radius: 7
                                                        color: cur ? Theme.accent : Theme.surface3
                                                        Icon {
                                                            anchors.centerIn: parent
                                                            text: modelData
                                                            font.pixelSize: 13
                                                            tint: cur ? Theme.onAccent : Theme.text
                                                        }
                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: win.patchSelected({ glyph: modelData })
                                                        }
                                                    }
                                                }
                                            }

                                            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.border; Layout.topMargin: 4; Layout.bottomMargin: 2 }

                                            Label {
                                                text: "Example Commands (Click to apply)"
                                                font.weight: Font.DemiBold
                                                font.pixelSize: Theme.fsS + 1
                                                color: Theme.accent
                                            }

                                            Repeater {
                                                model: ["Shell", "Apps", "Media", "Session"]
                                                delegate: ColumnLayout {
                                                    required property string modelData
                                                    Layout.fillWidth: true
                                                    spacing: 4
                                                    Label {
                                                        text: modelData
                                                        font.pixelSize: Theme.fsS
                                                        font.weight: Font.DemiBold
                                                        color: Theme.subtext
                                                    }
                                                    Flow {
                                                        Layout.fillWidth: true
                                                        spacing: 5
                                                        Repeater {
                                                            model: WidgetPresets.buttonExamples.filter(e => e.category === modelData)
                                                            delegate: Chip {
                                                                required property var modelData
                                                                implicitHeight: 26
                                                                glyph: modelData.glyph
                                                                text: modelData.label
                                                                active: (win.selWidget?.command ?? "") === modelData.cmd
                                                                onClicked: win.patchSelected({
                                                                    label: modelData.label,
                                                                    glyph: modelData.glyph,
                                                                    command: modelData.cmd
                                                                })
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // 10. TEXT LABEL
                                    Rectangle {
                                        visible: win.selWidget?.type === "label"
                                        Layout.fillWidth: true
                                        implicitHeight: lblPropCol.implicitHeight + 20
                                        radius: Theme.radiusS + 2
                                        color: Theme.surface2
                                        border.width: 1; border.color: Theme.border

                                        ColumnLayout {
                                            id: lblPropCol
                                            anchors { fill: parent; margins: 10 }
                                            spacing: 8
                                            Label { text: "Text Label Settings"; font.weight: Font.DemiBold; font.pixelSize: Theme.fsS + 1 }

                                            Label { text: "Main Text"; font.pixelSize: Theme.fsS; color: Theme.subtext }
                                            TextField {
                                                Layout.fillWidth: true
                                                height: 34
                                                placeholder: "Enter label text…"
                                                text: win.selWidget?.text ?? ""
                                                onEdited: win.patchSelected({ text: text })
                                                onAccepted: win.patchSelected({ text: text })
                                            }

                                            Label { text: "Secondary Text / Subtext (optional)"; font.pixelSize: Theme.fsS; color: Theme.subtext }
                                            TextField {
                                                Layout.fillWidth: true
                                                height: 32
                                                placeholder: "Optional subtitle or quote author…"
                                                text: win.selWidget?.subtext ?? ""
                                                onEdited: win.patchSelected({ subtext: text })
                                                onAccepted: win.patchSelected({ subtext: text })
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { text: "Font Size (" + (win.selWidget?.fontSize ?? 32) + "px)"; font.pixelSize: Theme.fsS; Layout.preferredWidth: 118 }
                                                Slider {
                                                    Layout.fillWidth: true
                                                    value: (win.selWidget?.fontSize ?? 32) - 10
                                                    max: 110
                                                    onMoved: v => win.patchSelected({ fontSize: Math.round(v + 10) })
                                                }
                                            }

                                            RowLayout {
                                                visible: (win.selWidget?.subtext ?? "") !== ""
                                                Layout.fillWidth: true
                                                Label { text: "Subtext Size (" + (win.selWidget?.subtextSize ?? 15) + "px)"; font.pixelSize: Theme.fsS; Layout.preferredWidth: 118 }
                                                Slider {
                                                    Layout.fillWidth: true
                                                    value: (win.selWidget?.subtextSize ?? 15) - 10
                                                    max: 42
                                                    onMoved: v => win.patchSelected({ subtextSize: Math.round(v + 10) })
                                                }
                                            }

                                            Label { text: "Font Weight"; font.pixelSize: Theme.fsS; color: Theme.subtext }
                                            Segmented {
                                                options: [
                                                    { label: "Light", value: "light" },
                                                    { label: "Normal", value: "normal" },
                                                    { label: "Medium", value: "medium" },
                                                    { label: "Semi", value: "demibold" },
                                                    { label: "Bold", value: "bold" }
                                                ]
                                                current: win.selWidget?.fontWeight ?? "bold"
                                                onPicked: v => win.patchSelected({ fontWeight: v })
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Italic Style" }
                                                Toggle { checked: win.selWidget?.italic === true; onToggled: v => win.patchSelected({ italic: v }) }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Word Wrap" }
                                                Toggle { checked: win.selWidget?.wrap !== false; onToggled: v => win.patchSelected({ wrap: v }) }
                                            }

                                            Label { text: "Font Family (empty = Theme font)"; font.pixelSize: Theme.fsS; color: Theme.subtext }
                                            TextField {
                                                Layout.fillWidth: true
                                                height: 32
                                                placeholder: Theme.font
                                                text: win.selWidget?.fontFamily ?? ""
                                                onEdited: win.patchSelected({ fontFamily: text })
                                                onAccepted: win.patchSelected({ fontFamily: text })
                                            }
                                            Flow {
                                                Layout.fillWidth: true; spacing: 5
                                                Repeater {
                                                    model: [
                                                        { label: "Theme Default", val: "" },
                                                        { label: "Monospace", val: "monospace" },
                                                        { label: "Sans", val: "Noto Sans" },
                                                        { label: "Serif", val: "Noto Serif" }
                                                    ]
                                                    delegate: Chip {
                                                        required property var modelData
                                                        implicitHeight: 24
                                                        text: modelData.label
                                                        active: (win.selWidget?.fontFamily ?? "") === modelData.val
                                                        onClicked: win.patchSelected({ fontFamily: modelData.val })
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Horizontal Align" }
                                                Segmented {
                                                    options: [
                                                        { label: "Left", value: "left" },
                                                        { label: "Center", value: "center" },
                                                        { label: "Right", value: "right" }
                                                    ]
                                                    current: win.selWidget?.align ?? "center"
                                                    onPicked: v => win.patchSelected({ align: v })
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Vertical Align" }
                                                Segmented {
                                                    options: [
                                                        { label: "Top", value: "top" },
                                                        { label: "Middle", value: "center" },
                                                        { label: "Bottom", value: "bottom" }
                                                    ]
                                                    current: win.selWidget?.valign ?? "center"
                                                    onPicked: v => win.patchSelected({ valign: v })
                                                }
                                            }

                                            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.border }

                                            // Main Text Color
                                            Label { text: "Main Text Color"; font.pixelSize: Theme.fsS; color: Theme.subtext }
                                            Flow {
                                                Layout.fillWidth: true; spacing: 5
                                                Chip {
                                                    implicitHeight: 24; text: "Theme Text"
                                                    active: (win.selWidget?.textColor ?? "") === ""
                                                    onClicked: win.patchSelected({ textColor: "" })
                                                }
                                                Chip {
                                                    implicitHeight: 24; text: "Widget / Accent"
                                                    active: (win.selWidget?.textColor ?? "") === "accent"
                                                    onClicked: win.patchSelected({ textColor: "accent" })
                                                }
                                                Chip {
                                                    implicitHeight: 24; text: "Subtext"
                                                    active: (win.selWidget?.textColor ?? "") === "subtext"
                                                    onClicked: win.patchSelected({ textColor: "subtext" })
                                                }
                                                Repeater {
                                                    model: WidgetPresets.colorSwatches.filter(c => c !== "")
                                                    delegate: Rectangle {
                                                        required property string modelData
                                                        readonly property bool active: (win.selWidget?.textColor ?? "") === modelData
                                                        width: 24; height: 24; radius: 12
                                                        color: modelData
                                                        border.width: active ? 2.5 : 1
                                                        border.color: active ? Theme.text : Theme.border
                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: win.patchSelected({ textColor: modelData })
                                                        }
                                                    }
                                                }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true; spacing: 6
                                                TextField {
                                                    id: lblTextHexInput
                                                    Layout.fillWidth: true; height: 30
                                                    placeholder: "Custom text hex (#ffffff)…"
                                                    text: /^#[0-9a-fA-F]{6}$/.test(win.selWidget?.textColor ?? "") ? (win.selWidget?.textColor ?? "") : ""
                                                    onAccepted: {
                                                        const v = text.trim();
                                                        if (v === "" || /^#[0-9a-fA-F]{6}$/.test(v))
                                                            win.patchSelected({ textColor: v });
                                                    }
                                                }
                                                Button {
                                                    text: "Set"; implicitHeight: 28
                                                    onClicked: {
                                                        const v = lblTextHexInput.text.trim();
                                                        if (v === "" || /^#[0-9a-fA-F]{6}$/.test(v))
                                                            win.patchSelected({ textColor: v });
                                                    }
                                                }
                                            }

                                            // Subtext Color
                                            Label {
                                                visible: (win.selWidget?.subtext ?? "") !== ""
                                                text: "Subtext Color"; font.pixelSize: Theme.fsS; color: Theme.subtext
                                            }
                                            Flow {
                                                visible: (win.selWidget?.subtext ?? "") !== ""
                                                Layout.fillWidth: true; spacing: 5
                                                Chip {
                                                    implicitHeight: 24; text: "Widget / Accent"
                                                    active: (win.selWidget?.subtextColor ?? "") === ""
                                                    onClicked: win.patchSelected({ subtextColor: "" })
                                                }
                                                Chip {
                                                    implicitHeight: 24; text: "Theme Text"
                                                    active: (win.selWidget?.subtextColor ?? "") === "text"
                                                    onClicked: win.patchSelected({ subtextColor: "text" })
                                                }
                                                Chip {
                                                    implicitHeight: 24; text: "Subtext"
                                                    active: (win.selWidget?.subtextColor ?? "") === "subtext"
                                                    onClicked: win.patchSelected({ subtextColor: "subtext" })
                                                }
                                                Repeater {
                                                    model: WidgetPresets.colorSwatches.filter(c => c !== "")
                                                    delegate: Rectangle {
                                                        required property string modelData
                                                        readonly property bool active: (win.selWidget?.subtextColor ?? "") === modelData
                                                        width: 24; height: 24; radius: 12
                                                        color: modelData
                                                        border.width: active ? 2.5 : 1
                                                        border.color: active ? Theme.text : Theme.border
                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: win.patchSelected({ subtextColor: modelData })
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // 11. IMAGE / PHOTO
                                    Rectangle {
                                        visible: win.selWidget?.type === "image"
                                        Layout.fillWidth: true
                                        implicitHeight: imgPropCol.implicitHeight + 20
                                        radius: Theme.radiusS + 2
                                        color: Theme.surface2
                                        border.width: 1; border.color: Theme.border

                                        ColumnLayout {
                                            id: imgPropCol
                                            anchors { fill: parent; margins: 10 }
                                            spacing: 8
                                            Label { text: "Image / Photo Settings"; font.weight: Font.DemiBold; font.pixelSize: Theme.fsS + 1 }

                                            Label { text: "Image File Path or URL (supports PNG, JPG, WebP, animated GIF)"; font.pixelSize: Theme.fsS; color: Theme.subtext }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 6
                                                TextField {
                                                    Layout.fillWidth: true
                                                    height: 34
                                                    placeholder: "/path/to/image.png, ~/Pictures/..., or https://..."
                                                    text: win.selWidget?.imagePath ?? ""
                                                    onEdited: win.patchSelected({ imagePath: text })
                                                    onAccepted: {
                                                        win.patchSelected({ imagePath: text });
                                                        win.focusCanvas();
                                                    }
                                                }
                                                Button {
                                                    text: imagePickerProc.running ? "Opening…" : "Browse…"
                                                    glyph: "\uf07c"
                                                    primary: true
                                                    implicitHeight: 34
                                                    onClicked: win.openImageFilePicker()
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Shape" }
                                                Segmented {
                                                    options: [
                                                        { label: "Rounded", value: false },
                                                        { label: "Circular", value: true }
                                                    ]
                                                    current: win.selWidget?.circularCard === true
                                                    onPicked: v => win.patchSelected({ circularCard: v })
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { Layout.fillWidth: true; text: "Image Fill Mode" }
                                                Segmented {
                                                    options: [
                                                        { label: "Crop", value: "crop" },
                                                        { label: "Fit", value: "fit" },
                                                        { label: "Stretch", value: "stretch" }
                                                    ]
                                                    current: win.selWidget?.fillMode ?? "crop"
                                                    onPicked: v => win.patchSelected({ fillMode: v })
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { text: "Image Opacity (" + Math.round((win.selWidget?.imageOpacity ?? 1.0) * 100) + "%)"; font.pixelSize: Theme.fsS; Layout.preferredWidth: 132 }
                                                Slider {
                                                    Layout.fillWidth: true
                                                    value: (win.selWidget?.imageOpacity ?? 1.0) - 0.1
                                                    max: 0.9
                                                    onMoved: v => win.patchSelected({ imageOpacity: Math.round((v + 0.1) * 100) / 100 })
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Label { text: "Frame Padding (" + Math.round(win.selWidget?.padding ?? 0) + "px)"; font.pixelSize: Theme.fsS; Layout.preferredWidth: 132 }
                                                Slider {
                                                    Layout.fillWidth: true
                                                    value: win.selWidget?.padding ?? 0
                                                    max: 32
                                                    onMoved: v => win.patchSelected({ padding: Math.round(v) })
                                                }
                                            }

                                            Label { text: "Caption Overlay (optional)"; font.pixelSize: Theme.fsS; color: Theme.subtext }
                                            TextField {
                                                Layout.fillWidth: true
                                                height: 32
                                                placeholder: "Optional caption text…"
                                                text: win.selWidget?.caption ?? ""
                                                onEdited: win.patchSelected({ caption: text })
                                                onAccepted: win.patchSelected({ caption: text })
                                            }

                                            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.border }

                                            Label { text: "Quick Pick from Wallpaper Library"; font.pixelSize: Theme.fsS; font.weight: Font.DemiBold; color: Theme.accent }
                                            Flow {
                                                Layout.fillWidth: true
                                                spacing: 6
                                                Repeater {
                                                    model: win.visible && win.selWidget?.type === "image" ? Wallpaper.files : []
                                                    delegate: Rectangle {
                                                        required property string modelData
                                                        readonly property bool cur: (win.selWidget?.imagePath ?? "") === modelData
                                                        width: 82; height: 52; radius: 6
                                                        color: Theme.surface3; clip: true
                                                        border.width: cur ? 2.5 : 1
                                                        border.color: cur ? Theme.accent : Theme.border
                                                        Image {
                                                            anchors.fill: parent
                                                            source: "file://" + modelData
                                                            fillMode: Image.PreserveAspectCrop
                                                            sourceSize: Qt.size(164, 104)
                                                            asynchronous: true
                                                            cache: false
                                                        }
                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: win.patchSelected({ imagePath: modelData })
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
