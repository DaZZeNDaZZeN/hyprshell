pragma Singleton

import Quickshell
import Quickshell.Hyprland
import QtQuick
import qs.config

// Which overlay panel is open, and on which screen. Only one at a time.
Singleton {
    id: root
    property string active: ""
    property string screenName: ""
    property string page: ""
    property bool locked: false
    property var registry: ({})     // name -> window, used by the debug `grab` IPC
    function grab(name, file) {
        if (root.locked) return "locked";
        if (!name || !Object.prototype.hasOwnProperty.call(registry, name)) return "no such window";
        const w = registry[name];
        if (!w) return "no such window";
        (w.holder ?? w.grabItem).grabToImage(r => r.saveToFile(file));
        return "ok";
    }

    onLockedChanged: {
        if (locked) closeImmediate();
    }

    function focusedScreen() {
        const m = Hyprland.focusedMonitor;
        if (m) return m.name;
        return Quickshell.screens.length ? Quickshell.screens[0].name : "";
    }
    property real anchorX: -1
    function open(name, page) {
        if (root.locked) return;
        if (name === "controlcenter") anchorX = -1;
        screenName = focusedScreen();
        root.page = page ?? "";
        active = name;
    }
    function openAt(name, page, screen, x) {
        if (root.locked) return;
        const targetScreen = screen || focusedScreen();
        if (active === name && screenName === targetScreen && anchorX >= 0 && Math.abs(anchorX - x) < 28) {
            close();
            return;
        }
        anchorX = x ?? -1;
        screenName = targetScreen;
        root.page = page ?? "";
        active = name;
    }
    property bool instantClose: false
    property var pendingWs: null

    function close() { instantClose = false; active = ""; }
    function closeImmediate() { instantClose = true; active = ""; instantClose = false; }
    function toggle(name, page) {
        if (root.locked) return;
        const p = page ?? "";
        if (active === name && screenName === focusedScreen() && (p === "" || root.page === p || (name === "controlcenter" && p === "main" && root.page === ""))) close();
        else open(name, p);
    }
    function isOpen(name, screen) { return !root.locked && active === name && screenName === screen; }

    function dispatchWs(ws) {
        if (root.locked) return;
        if (typeof ws === "number") {
            if (!isFinite(ws)) return;
            Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.focus({ workspace = " + Math.trunc(ws) + " })"]);
            return;
        }
        const s = String(ws);
        if (!/^(?:[0-9]+|[+-][0-9]+|e[+-][0-9]+|r[+-][0-9]+|m[+-][0-9]+|name:[a-zA-Z0-9_.-]+|special(?::[a-zA-Z0-9_.-]+)?)$/.test(s)) return;
        Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.focus({ workspace = \"" + s + "\" })"]);
    }

    function switchWorkspace(ws) {
        if (root.locked) return;
        if (root.active !== "") {
            root.pendingWs = ws;
            root.closeImmediate();
            wsSwitchTimer.restart();
        } else {
            root.dispatchWs(ws);
        }
    }

    Timer {
        id: wsSwitchTimer
        interval: 60
        onTriggered: {
            if (root.pendingWs !== null) {
                const target = root.pendingWs;
                root.pendingWs = null;
                root.dispatchWs(target);
            }
        }
    }

    property bool _dirtyMonitors: false
    property bool _dirtyWorkspaces: false
    property bool _dirtyToplevels: false

    function refreshHypr() {
        _dirtyMonitors = false;
        _dirtyWorkspaces = false;
        _dirtyToplevels = false;
        Hyprland.refreshMonitors();
        Hyprland.refreshWorkspaces();
        Hyprland.refreshToplevels();
    }

    Component.onCompleted: refreshHypr()

    Timer {
        id: refreshTimer
        interval: 80
        onTriggered: {
            if (root._dirtyMonitors) { root._dirtyMonitors = false; Hyprland.refreshMonitors(); }
            if (root._dirtyWorkspaces) { root._dirtyWorkspaces = false; Hyprland.refreshWorkspaces(); }
            if (root._dirtyToplevels) { root._dirtyToplevels = false; Hyprland.refreshToplevels(); }
        }
    }

    Connections {
        target: Hyprland
        function onRawEvent(ev) {
            const n = ev.name;
            if (n === "openwindow" || n === "closewindow" || n === "movewindowv2" || n === "movewindow") {
                root._dirtyWorkspaces = true;
                root._dirtyToplevels = true;
                refreshTimer.restart();
            } else if (n === "activewindow" || n === "changefloatingmode" || n === "fullscreen") {
                root._dirtyToplevels = true;
                refreshTimer.restart();
            } else if (n === "workspacev2" || n === "workspace" || n === "createworkspacev2" || n === "destroyworkspacev2") {
                root._dirtyWorkspaces = true;
                refreshTimer.restart();
            } else if (n === "focusedmon" || n === "monitoradded" || n === "monitorremoved") {
                root._dirtyMonitors = true;
                root._dirtyWorkspaces = true;
                refreshTimer.restart();
            }
        }
    }
}
