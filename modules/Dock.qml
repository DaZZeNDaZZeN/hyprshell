import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import QtQuick
import QtQuick.Effects
import qs.config
import qs.components
import qs.services

// Application dock: pinned + running apps, floating or attached, optional auto-hide, window count badge & live hover miniatures.
Variants {
    model: Config.o.dockEnabled ? Quickshell.screens.slice(0, 1) : []

    PanelWindow {
        id: win
        required property var modelData
        screen: modelData
        readonly property int isz: Config.o.dockIconSize
        readonly property int pad: 10
        readonly property bool floating: Config.o.dockFloating
        readonly property int gap: floating ? 8 : 0
        readonly property int dockH: isz + pad * 2 + 6
        readonly property bool autoHide: Config.o.dockAutoHide
        readonly property int activeWsId: Hyprland.monitorFor(win.screen)?.activeWorkspace?.id ?? 1
        readonly property bool wsEmpty: (autoHide && Config.o.dockKeepOnEmpty) && (ToplevelManager.toplevels.values.length === 0
            || !Hyprland.toplevels.values.some(t => t.workspace && t.workspace.id === win.activeWsId))
        property bool pointerInside: false
        property string menuKey: ""
        property string hoverKey: ""
        property real hoverCenterX: win.width / 2
        property var openOrder: []
        property int dragFromIdx: -1
        property int dragTargetIdx: -1
        property real dragOffsetX: 0
        readonly property bool isDragging: dragFromIdx >= 0
        readonly property var hoveredEntry: (!isDragging && hoverKey !== "") ? (entries.find(e => e.key === hoverKey) ?? null) : null
        readonly property bool previewShown: !isDragging && menuKey === "" && hoveredEntry !== null && hoveredEntry.tops.length > 0
        readonly property int extraTopSpace: 196
        readonly property bool hidden: autoHide && !(Config.o.dockKeepOnEmpty && wsEmpty) && !pointerInside && menuKey === "" && !previewShown && !isDragging && !Panels.active

        anchors { left: true; right: true; bottom: true }
        implicitHeight: dockH + gap * 2 + extraTopSpace
        exclusionMode: ExclusionMode.Normal
        exclusiveZone: autoHide ? 0 : dockH + gap * 2
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "hyprshell-dock"
        color: "transparent"
        mask: Region { item: win.hidden ? trigger : maskItem }

        function canonId(id) {
            if (id === "@launcher") return "@launcher";
            return (Apps.lookup(id)?.id ?? id ?? "").toLowerCase();
        }

        function resolveToplevelAppId(t, hyprTops) {
            if (!t) return "";
            if (t.appId && t.appId.trim() !== "") return t.appId.trim();
            const hList = hyprTops || Hyprland.toplevels.values;
            const ht = hList.find(h => h && h.wayland === t);
            const ipc = ht ? ht.lastIpcObject : null;
            if (ipc) {
                if (ipc.class && ipc.class.trim() !== "") return ipc.class.trim();
                if (ipc.initialClass && ipc.initialClass.trim() !== "") return ipc.initialClass.trim();
                if (ipc.pid > 0) {
                    const sibling = hList.find(h => h && h !== ht && h.lastIpcObject && h.lastIpcObject.pid === ipc.pid
                        && ((h.wayland && h.wayland.appId && h.wayland.appId.trim() !== "")
                            || (h.lastIpcObject.class && h.lastIpcObject.class.trim() !== "")));
                    if (sibling) {
                        return (sibling.wayland?.appId || sibling.lastIpcObject?.class || "").trim();
                    }
                    return "@pid-" + ipc.pid;
                }
            }
            return ht?.address ? ("@window-" + ht.address) : "@unknown-window";
        }

        function closeToplevel(t) {
            if (!t) return;
            t.close();
            const ht = Hyprland.toplevels.values.find(h => h && h.wayland === t);
            const addr = ht?.address ?? ht?.lastIpcObject?.address ?? "";
            if (addr) {
                const hex = String(addr).startsWith("0x") ? String(addr) : ("0x" + String(addr));
                if (/^0x[0-9a-fA-F]+$/.test(hex)) {
                    Hyprland.dispatch("closewindow address:" + hex);
                }
            }
        }

        readonly property string launcherPos: Config.o.dockLauncherPosition || "pinned"
        readonly property var effectivePinned: {
            const raw = Config.o.dockPinned ? Config.o.dockPinned.slice() : [];
            if (Config.o.dockShowLauncher && win.launcherPos === "pinned") {
                if (!raw.includes("@launcher")) raw.unshift("@launcher");
                return raw;
            }
            return raw.filter(p => p !== "@launcher");
        }

        function syncOpenOrder() {
            const tops = ToplevelManager.toplevels.values;
            const hyprTops = Hyprland.toplevels.values;
            const runningKeys = [];
            for (const t of tops) {
                const k = canonId(resolveToplevelAppId(t, hyprTops));
                if (k && !runningKeys.includes(k)) runningKeys.push(k);
            }
            const next = win.openOrder.filter(k => runningKeys.includes(k));
            for (const k of runningKeys) {
                if (!next.includes(k)) next.push(k);
            }
            if (next.length !== win.openOrder.length || next.some((k, i) => k !== win.openOrder[i])) {
                win.openOrder = next;
            }
        }

        Connections {
            target: ToplevelManager.toplevels
            function onValuesChanged() { win.syncOpenOrder(); }
        }

        // Apps shown in the dock:
        // - "workspace": 1. all opened apps ordered by workspace & leftmost window, 2. all closed pinned apps
        // - "pinned":    1. all pinned apps, 2. other opened apps in order of opening
        readonly property var entries: {
            const tops = ToplevelManager.toplevels.values;
            const hyprTops = Hyprland.toplevels.values;
            const orderMode = Config.o.dockOrder;
            const openOrd = win.openOrder;
            const list = win.effectivePinned.map((p, idx) => ({
                id: p,
                key: canonId(p),
                isLauncher: p === "@launcher",
                fixedSide: "",
                pinned: true,
                pinIdx: idx,
                openIdx: -1,
                tops: [],
                minWs: Infinity,
                minX: Infinity,
                minY: Infinity
            }));

            function winPos(t) {
                const ht = hyprTops.find(h => h && h.wayland === t);
                const ipc = ht ? ht.lastIpcObject : null;
                const rawWs = ht?.workspace?.id ?? ipc?.workspace?.id ?? 999999;
                const ws = rawWs > 0 ? rawWs : (100000 - rawWs);
                const x = (ipc && ipc.at && typeof ipc.at[0] === "number") ? ipc.at[0] : 999999;
                const y = (ipc && ipc.at && typeof ipc.at[1] === "number") ? ipc.at[1] : 999999;
                return { ws: ws, x: x, y: y };
            }

            let nextIdx = 0;
            for (const t of tops) {
                const ht = hyprTops.find(h => h && h.wayland === t);
                if (ht?.lastIpcObject && ht.lastIpcObject.mapped === false) continue;
                const resolvedId = resolveToplevelAppId(t, hyprTops);
                const k = canonId(resolvedId);
                if (!k) continue;
                let e = list.find(x => x.key === k);
                if (!e) {
                    const oIdx = openOrd.indexOf(k);
                    e = {
                        id: resolvedId,
                        key: k,
                        pinned: false,
                        pinIdx: 9999 + nextIdx,
                        openIdx: oIdx >= 0 ? oIdx : (1000 + nextIdx),
                        tops: [],
                        minWs: Infinity,
                        minX: Infinity,
                        minY: Infinity
                    };
                    nextIdx++;
                    list.push(e);
                }
                e.tops.push(t);
            }

            for (const e of list) {
                if (e.tops.length > 0) {
                    const withPos = e.tops.map(t => ({ t: t, pos: winPos(t) }));
                    withPos.sort((a, b) => (a.pos.ws - b.pos.ws) || (a.pos.x - b.pos.x) || (a.pos.y - b.pos.y));
                    e.tops = withPos.map(w => w.t);
                    e.minWs = withPos[0].pos.ws;
                    e.minX = withPos[0].pos.x;
                    e.minY = withPos[0].pos.y;
                }
            }

            if (orderMode === "pinned") {
                list.sort((a, b) => {
                    if (a.pinned !== b.pinned) return a.pinned ? -1 : 1;
                    if (a.pinned) return a.pinIdx - b.pinIdx;
                    return a.openIdx - b.openIdx;
                });
            } else {
                list.sort((a, b) => {
                    const aRun = a.tops.length > 0;
                    const bRun = b.tops.length > 0;
                    if (aRun !== bRun) return aRun ? -1 : 1;
                    if (aRun) {
                        if (a.minWs !== b.minWs) return a.minWs - b.minWs;
                        if (a.minX !== b.minX) return a.minX - b.minX;
                        if (a.minY !== b.minY) return a.minY - b.minY;
                    }
                    return a.pinIdx - b.pinIdx;
                });
            }

            if (Config.o.dockShowLauncher && win.launcherPos !== "pinned") {
                const fixedEntry = {
                    id: "@launcher",
                    key: "@launcher",
                    isLauncher: true,
                    fixedSide: win.launcherPos,
                    pinned: false,
                    pinIdx: win.launcherPos === "left" ? -1 : 999999,
                    openIdx: -1,
                    tops: [],
                    minWs: Infinity,
                    minX: Infinity,
                    minY: Infinity
                };
                if (win.launcherPos === "left") list.unshift(fixedEntry);
                else list.push(fixedEntry);
            }

            return list;
        }

        function canDragEntry(idx) {
            const e = entries[idx];
            if (!e || e.fixedSide) return false;
            if (Config.o.dockOrder === "pinned") return true;
            return e.pinned && e.tops.length === 0;
        }

        function dragGroupBounds(idx) {
            const e = entries[idx];
            if (!e || e.fixedSide) return { min: idx, max: idx };
            if (Config.o.dockOrder === "pinned") {
                let min = idx, max = idx;
                while (min > 0 && !entries[min - 1].fixedSide && entries[min - 1].pinned === e.pinned) min--;
                while (max < entries.length - 1 && !entries[max + 1].fixedSide && entries[max + 1].pinned === e.pinned) max++;
                return { min: min, max: max };
            } else {
                // In "workspace" mode, only closed pinned apps (Group 2) can be dragged
                let min = idx, max = idx;
                while (min > 0 && !entries[min - 1].fixedSide && entries[min - 1].pinned && entries[min - 1].tops.length === 0) min--;
                while (max < entries.length - 1 && !entries[max + 1].fixedSide && entries[max + 1].pinned && entries[max + 1].tops.length === 0) max++;
                return { min: min, max: max };
            }
        }

        function commitReorder(fromIdx, toIdx) {
            if (fromIdx === toIdx || fromIdx < 0 || toIdx < 0 || fromIdx >= entries.length || toIdx >= entries.length) return;
            const moved = entries[fromIdx];
            if (!moved || moved.fixedSide) return;

            if (Config.o.dockOrder === "pinned") {
                if (moved.pinned) {
                    const bounds = dragGroupBounds(fromIdx);
                    const pinned = win.effectivePinned.slice();
                    const localFrom = fromIdx - bounds.min;
                    const localTo = toIdx - bounds.min;
                    if (localFrom >= 0 && localFrom < pinned.length && localTo >= 0 && localTo < pinned.length) {
                        const [item] = pinned.splice(localFrom, 1);
                        pinned.splice(localTo, 0, item);
                        Config.o.dockPinned = pinned;
                    }
                } else {
                    const bounds = dragGroupBounds(fromIdx);
                    const unpinnedKeys = entries.slice(bounds.min, bounds.max + 1).map(x => x.key);
                    const localFrom = fromIdx - bounds.min;
                    const localTo = toIdx - bounds.min;
                    if (localFrom >= 0 && localFrom < unpinnedKeys.length && localTo >= 0 && localTo < unpinnedKeys.length) {
                        const [k] = unpinnedKeys.splice(localFrom, 1);
                        unpinnedKeys.splice(localTo, 0, k);
                        const pinnedKeys = win.openOrder.filter(ok => !unpinnedKeys.includes(ok));
                        win.openOrder = pinnedKeys.concat(unpinnedKeys);
                    }
                }
            } else {
                // "workspace" mode: reordering closed pinned apps
                const bounds = dragGroupBounds(fromIdx);
                const closedEntries = entries.slice(bounds.min, bounds.max + 1);
                const localFrom = fromIdx - bounds.min;
                const localTo = toIdx - bounds.min;
                if (localFrom < 0 || localFrom >= closedEntries.length || localTo < 0 || localTo >= closedEntries.length) return;
                const closedIds = closedEntries.map(x => x.id);
                const [movedId] = closedIds.splice(localFrom, 1);
                closedIds.splice(localTo, 0, movedId);

                const closedKeySet = {};
                for (const ce of closedEntries) closedKeySet[ce.key] = true;

                const pinned = win.effectivePinned.slice();
                let ci = 0;
                for (let i = 0; i < pinned.length; i++) {
                    const pk = canonId(pinned[i]);
                    if (closedKeySet[pk] && ci < closedIds.length) {
                        pinned[i] = closedIds[ci++];
                    }
                }
                Config.o.dockPinned = pinned;
            }
        }
        function togglePin(e) {
            if (e.isLauncher) {
                Config.o.dockShowLauncher = false;
                Config.o.dockPinned = Config.o.dockPinned.filter(p => p !== "@launcher");
                return;
            }
            const cur = win.effectivePinned.slice();
            const i = cur.findIndex(p => canonId(p) === e.key);
            if (i >= 0) cur.splice(i, 1); else cur.push(e.id);
            Config.o.dockPinned = cur;
        }

        Timer { id: hideDelay; interval: 500; onTriggered: { win.pointerInside = false; win.hoverKey = ""; } }
        Timer { id: previewHideDelay; interval: 200; onTriggered: if (!winHover.hovered || !previewHover.hovered) win.hoverKey = "" }
        HoverHandler {
            id: winHover
            onHoveredChanged: {
                if (hovered) { hideDelay.stop(); win.pointerInside = true; Panels.refreshHypr(); }
                else { hideDelay.restart(); previewHideDelay.restart(); win.menuKey = ""; }
            }
        }
        Item { id: trigger; width: Math.max(420, dock.width); height: 3; anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter }
        Item {
            id: maskItem
            x: win.previewShown ? Math.min(dock.x, previewCard.x - 8) : dock.x
            y: win.previewShown || win.menuKey !== "" ? 0 : dock.y - 44
            width: win.previewShown ? Math.max(dock.x + dock.width, previewCard.x + previewCard.width + 8) - x : dock.width
            height: win.height - y
        }

        Component.onCompleted: {
            Panels.registry["dock"] = { holder: dock };
            win.syncOpenOrder();
        }

        // Live window miniatures popup on hover
        Rectangle {
            id: previewCard
            visible: opacity > 0.01 && win.hoveredEntry !== null && win.hoveredEntry.tops.length > 0
            opacity: win.previewShown ? 1 : 0
            scale: win.previewShown ? 1 : 0.95
            Behavior on opacity { NumberAnimation { duration: Theme.animFast } }
            Behavior on scale { NumberAnimation { duration: Theme.anim; easing.type: Easing.OutCubic } }
            width: previewRow.implicitWidth + 20
            height: 158
            x: Math.min(win.width - width - 12, Math.max(12, win.hoverCenterX - width / 2))
            y: dock.y - height - 10
            Behavior on x { NumberAnimation { duration: Theme.anim; easing.type: Easing.OutCubic } }
            radius: Theme.radiusL
            color: Theme.card
            border.width: 1
            border.color: Theme.border

            HoverHandler {
                id: previewHover
                onHoveredChanged: {
                    if (hovered) {
                        hideDelay.stop();
                        previewHideDelay.stop();
                        win.pointerInside = true;
                    } else {
                        previewHideDelay.restart();
                    }
                }
            }

            Row {
                id: previewRow
                anchors.centerIn: parent
                spacing: 10
                Repeater {
                    model: win.previewShown && win.hoveredEntry ? win.hoveredEntry.tops.slice(0, 5) : []
                    delegate: Rectangle {
                        id: thumbCard
                        required property var modelData
                        width: 188
                        height: 138
                        radius: Theme.radius
                        color: thumbMa.containsMouse ? Theme.surface3 : Theme.surface2
                        border.width: modelData.activated ? 2 : 1
                        border.color: modelData.activated ? Theme.accent : (thumbMa.containsMouse ? Theme.accentSoft : Theme.border)
                        Behavior on color { ColorAnimation { duration: Theme.animFast } }
                        clip: true

                        // Header with title + close
                        Item {
                            id: thumbHeader
                            x: 8; y: 5; width: parent.width - 16; height: 22
                            Label {
                                anchors { left: parent.left; right: closeWinBtn.left; rightMargin: 4; verticalCenter: parent.verticalCenter }
                                text: thumbCard.modelData.title || thumbCard.modelData.appId || "Window"
                                font.pixelSize: Theme.fsS
                                font.weight: Font.Medium
                                color: Theme.text
                            }
                            Rectangle {
                                id: closeWinBtn
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                width: 18; height: 18; radius: 9
                                color: closeMa.containsMouse ? Theme.danger : "transparent"
                                Icon {
                                    anchors.centerIn: parent
                                    text: "\uf00d"
                                    font.pixelSize: 9
                                    tint: closeMa.containsMouse ? Theme.onAccent : Theme.subtext
                                }
                                MouseArea {
                                    id: closeMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (win.hoveredEntry && win.hoveredEntry.tops.length <= 1) {
                                            win.hoverKey = "";
                                        }
                                        win.closeToplevel(thumbCard.modelData);
                                    }
                                }
                            }
                        }

                        // Static window miniature via supersampled mipmapped ScreencopyView + subtle anti-aliasing blur
                        ClippingRectangle {
                            anchors { left: parent.left; right: parent.right; top: thumbHeader.bottom; bottom: parent.bottom; margins: 6; topMargin: 2 }
                            radius: Theme.radiusS
                            color: Theme.bg
                            ScreencopyView {
                                id: scv
                                width: Config.o.previewAntialiasing ? Math.max(1, parent.width * 2) : Math.max(1, parent.width)
                                height: Config.o.previewAntialiasing ? Math.max(1, parent.height * 2) : Math.max(1, parent.height)
                                captureSource: win.previewShown ? thumbCard.modelData : null
                                live: false
                                constraintSize: Qt.size(560, 340)
                                smooth: Config.o.previewAntialiasing
                                layer.enabled: true
                                layer.smooth: Config.o.previewAntialiasing
                                layer.mipmap: Config.o.previewAntialiasing
                                visible: false
                            }
                            MultiEffect {
                                anchors.fill: parent
                                source: scv
                                smooth: Config.o.previewAntialiasing
                                autoPaddingEnabled: false
                                blurEnabled: Config.o.previewBlur > 0.001
                                blurMax: 14
                                blur: Math.max(0, Math.min(1, Config.o.previewBlur))
                            }
                        }

                        MouseArea {
                            id: thumbMa
                            anchors { left: parent.left; right: parent.right; top: thumbHeader.bottom; bottom: parent.bottom }
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                thumbCard.modelData.activate();
                                win.hoverKey = "";
                            }
                        }
                    }
                }
            }
        }

        Rectangle {
            id: dock
            readonly property real contentW: row.implicitWidth + win.pad * 2
            width: win.floating ? contentW : win.width
            height: win.dockH
            x: (win.width - width) / 2
            y: win.hidden ? win.height + 4 : win.height - height - win.gap
            Behavior on y { NumberAnimation { duration: Theme.animSlow; easing.type: Easing.OutQuint } }
            Behavior on width { NumberAnimation { duration: Theme.anim; easing.type: Easing.OutCubic } }
            opacity: win.hidden ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: Theme.anim } }
            radius: win.floating ? Theme.radiusL : 0
            color: Theme.dockPanel
            border.width: win.floating ? 1 : 0
            border.color: Theme.border

            Row {
                id: row
                anchors.centerIn: parent
                spacing: 6
                Repeater {
                    model: win.entries
                    delegate: Item {
                        id: item
                        required property var modelData
                        required property int index
                        readonly property bool isLauncher: !!modelData.isLauncher
                        readonly property var entry: isLauncher ? null : Apps.lookup(modelData.id)
                        readonly property int winCount: modelData.tops.length
                        readonly property bool running: winCount > 0
                        readonly property bool focused: isLauncher ? (Panels.active === "launcher") : (running && modelData.tops.some(t => t.activated))
                        readonly property bool isBeingDragged: win.dragFromIdx === index
                        readonly property real stepW: width + row.spacing
                        readonly property real shiftX: {
                            if (win.dragFromIdx < 0 || isBeingDragged) return 0;
                            if (win.dragFromIdx < win.dragTargetIdx && index > win.dragFromIdx && index <= win.dragTargetIdx) return -stepW;
                            if (win.dragFromIdx > win.dragTargetIdx && index >= win.dragTargetIdx && index < win.dragFromIdx) return stepW;
                            return 0;
                        }
                        width: win.isz + 8; height: win.isz + 6
                        z: isBeingDragged ? 10 : 1
                        transform: Translate {
                            x: item.isBeingDragged ? win.dragOffsetX : item.shiftX
                            Behavior on x { enabled: !item.isBeingDragged; NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                        }

                        Rectangle {
                            anchors.fill: parent; radius: Theme.radiusS + 4
                            color: ma.containsMouse || item.isBeingDragged ? Theme.hover : "transparent"
                            Behavior on color { ColorAnimation { duration: Theme.animFast } }
                        }
                        Image {
                            id: icon
                            visible: !item.isLauncher
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: ma.containsMouse || item.isBeingDragged ? -4 : 0
                            width: win.isz; height: win.isz
                            sourceSize: Qt.size(win.isz * 2, win.isz * 2)
                            source: item.isLauncher ? "" : Apps.iconFor(entry?.icon ?? modelData.id)
                            smooth: true
                            scale: item.isBeingDragged ? 1.16 : (ma.pressed ? 0.88 : (ma.containsMouse ? 1.15 : 1))
                            Behavior on scale { NumberAnimation { duration: Theme.anim; easing.type: Easing.OutBack } }
                            Behavior on y { NumberAnimation { duration: Theme.anim; easing.type: Easing.OutBack } }
                        }
                        Rectangle {
                            id: launcherTile
                            visible: item.isLauncher
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: ma.containsMouse || item.isBeingDragged ? -4 : 0
                            width: win.isz; height: win.isz
                            radius: Math.round(win.isz * 0.26)
                            color: item.focused ? Theme.accent : Theme.surface3
                            border.width: 1
                            border.color: item.focused ? Theme.accent : Theme.border
                            scale: item.isBeingDragged ? 1.16 : (ma.pressed ? 0.88 : (ma.containsMouse ? 1.15 : 1))
                            Behavior on color { ColorAnimation { duration: Theme.animFast } }
                            Behavior on scale { NumberAnimation { duration: Theme.anim; easing.type: Easing.OutBack } }
                            Behavior on y { NumberAnimation { duration: Theme.anim; easing.type: Easing.OutBack } }
                            Icon {
                                anchors.centerIn: parent
                                text: "\uf00a"
                                font.pixelSize: Math.round(win.isz * 0.46)
                                tint: item.focused ? Theme.onAccent : Theme.accent
                            }
                        }

                        // Open window count badge
                        Rectangle {
                            visible: item.winCount > 0
                            anchors { right: parent.right; top: parent.top; rightMargin: 0; topMargin: -2 }
                            height: 18
                            width: Math.max(18, countLbl.implicitWidth + 8)
                            radius: 9
                            color: item.focused ? Theme.accent : Theme.surface3
                            border.width: 1.5
                            border.color: Theme.dockPanel
                            Label {
                                id: countLbl
                                anchors.centerIn: parent
                                text: item.winCount
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: item.focused ? Theme.onAccent : Theme.text
                            }
                        }

                        // Running indicator bar/dots at bottom
                        Row {
                            visible: item.running
                            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: -1 }
                            spacing: 3
                            Repeater {
                                model: Math.min(item.winCount, 4)
                                delegate: Rectangle {
                                    required property int index
                                    width: index === 0 && item.focused ? 12 : 5
                                    height: 4
                                    radius: 2
                                    color: item.focused ? Theme.accent : Theme.subtext
                                    Behavior on width { NumberAnimation { duration: Theme.anim; easing.type: Easing.OutBack } }
                                }
                            }
                        }

                        MouseArea {
                            id: ma
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                            cursorShape: item.isBeingDragged ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                            property real pressMouseX: 0
                            property bool dragMoved: false

                            onPressed: m => {
                                if (m.button === Qt.LeftButton) {
                                    pressMouseX = m.x;
                                    dragMoved = false;
                                }
                            }
                            onPositionChanged: m => {
                                if (!(m.buttons & Qt.LeftButton)) return;
                                if (!win.canDragEntry(item.index)) return;
                                const dx = m.x - pressMouseX + (item.isBeingDragged ? win.dragOffsetX : 0);
                                if (!dragMoved && Math.abs(dx) > 6) {
                                    dragMoved = true;
                                    win.dragFromIdx = item.index;
                                    win.dragTargetIdx = item.index;
                                    win.hoverKey = "";
                                    win.menuKey = "";
                                }
                                if (dragMoved && win.dragFromIdx === item.index) {
                                    const bounds = win.dragGroupBounds(item.index);
                                    const minDx = (bounds.min - item.index) * item.stepW;
                                    const maxDx = (bounds.max - item.index) * item.stepW;
                                    const clampedDx = Math.max(minDx, Math.min(maxDx, dx));
                                    win.dragOffsetX = clampedDx;
                                    const slotOffset = Math.round(clampedDx / item.stepW);
                                    win.dragTargetIdx = Math.max(bounds.min, Math.min(bounds.max, item.index + slotOffset));
                                }
                            }
                            onReleased: m => {
                                if (dragMoved && win.dragFromIdx === item.index) {
                                    const from = win.dragFromIdx;
                                    const to = win.dragTargetIdx;
                                    win.dragFromIdx = -1;
                                    win.dragTargetIdx = -1;
                                    win.dragOffsetX = 0;
                                    win.commitReorder(from, to);
                                }
                            }
                            onCanceled: {
                                if (win.dragFromIdx === item.index) {
                                    win.dragFromIdx = -1;
                                    win.dragTargetIdx = -1;
                                    win.dragOffsetX = 0;
                                }
                                dragMoved = false;
                            }
                            onEntered: {
                                if (win.isDragging) return;
                                previewHideDelay.stop();
                                win.hoverCenterX = dock.x + row.x + item.x + item.width / 2;
                                win.hoverKey = item.modelData.key;
                            }
                            onExited: {
                                previewHideDelay.restart();
                            }
                            onClicked: m => {
                                if (dragMoved) { dragMoved = false; return; }
                                if (m.button === Qt.RightButton) { win.menuKey = win.menuKey === item.modelData.key ? "" : item.modelData.key; return; }
                                win.menuKey = "";
                                if (item.isLauncher) {
                                    Panels.toggle("launcher");
                                    return;
                                }
                                if (m.button === Qt.MiddleButton || !item.running) {
                                    if (item.entry) {
                                        item.entry.execute();
                                    } else if (item.modelData.id && !item.modelData.id.startsWith("@") && /^[a-zA-Z0-9._+-]+$/.test(item.modelData.id)) {
                                        Quickshell.execDetached(["gtk-launch", item.modelData.id]);
                                    }
                                } else {
                                    const t = item.modelData.tops;
                                    const i = t.findIndex(x => x.activated);
                                    t[(i + 1) % t.length].activate();
                                }
                            }
                        }
                        // Simple tooltip only when app is not running (running apps show the live miniatures card)
                        Rectangle {
                            visible: ma.containsMouse && !item.running && win.menuKey === "" && !win.isDragging
                            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.top; bottomMargin: 8 }
                            width: tip.implicitWidth + 20; height: 26; radius: 8; color: Theme.card; border.width: 1; border.color: Theme.border
                            Label { id: tip; anchors.centerIn: parent; text: item.isLauncher ? "App Launcher" : (item.entry?.name ?? (item.modelData.tops[0]?.title || item.modelData.id)); font.pixelSize: Theme.fsS + 1 }
                        }
                        // context menu
                        Rectangle {
                            id: menu
                            readonly property bool shown: win.menuKey !== "" && win.menuKey === item.modelData.key
                            visible: opacity > 0.01
                            opacity: shown ? 1 : 0
                            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.top; bottomMargin: shown ? 10 : 0 }
                            Behavior on opacity { NumberAnimation { duration: Theme.anim } }
                            Behavior on anchors.bottomMargin { NumberAnimation { duration: Theme.anim; easing.type: Easing.OutCubic } }
                            width: 170; height: mcol.implicitHeight + 12; radius: Theme.radius
                            color: Theme.card; border.width: 1; border.color: Theme.border
                            Column {
                                id: mcol
                                anchors { fill: parent; margins: 6 }
                                Repeater {
                                    model: menu.visible ? (item.isLauncher ? [
                                        { t: "Open launcher", g: "\uf00a", a: "launcher" },
                                        { t: item.modelData.fixedSide ? "Hide launcher" : "Unpin from dock", g: "\uf08d", a: "pin" },
                                    ] : [
                                        { t: "Open new window", g: "\uf067", a: "new" },
                                        { t: item.modelData.pinned ? "Unpin from dock" : "Pin to dock", g: "\uf08d", a: "pin" },
                                        { t: "Close window" + (item.modelData.tops.length > 1 ? "s" : ""), g: "\uf00d", a: "close", off: !item.running },
                                    ].filter(x => !x.off)) : []
                                    delegate: Rectangle {
                                        required property var modelData
                                        width: mcol.width; height: 32; radius: Theme.radiusS
                                        color: mm.containsMouse ? Theme.accentDim : "transparent"
                                        Row { x: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 10
                                            Icon { text: modelData.g; font.pixelSize: 12; tint: Theme.subtext }
                                            Label { text: modelData.t; font.pixelSize: Theme.fsS + 1 } }
                                        MouseArea { id: mm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                win.menuKey = "";
                                                win.hoverKey = "";
                                                if (modelData.a === "launcher") Panels.toggle("launcher");
                                                else if (modelData.a === "new") { if (item.entry) item.entry.execute(); }
                                                else if (modelData.a === "pin") win.togglePin(item.modelData);
                                                else for (const t of item.modelData.tops) win.closeToplevel(t);
                                            } }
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
