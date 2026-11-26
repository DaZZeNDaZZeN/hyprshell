pragma Singleton

import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import QtQuick
import qs.config

Singleton {
    id: root
    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool available: adapter !== null
    readonly property bool on: adapter?.enabled ?? false
    readonly property var devices: adapter ? adapter.devices.values : []
    readonly property var connectedDevices: devices.filter(d => root.isEffectivelyConnected(d))
    readonly property bool connected: connectedDevices.length > 0

    readonly property string btHelper: Qt.resolvedUrl("../scripts/bt-connect.py").toString().replace("file://", "")

    // D-Bus object path currently being paired/connected by bt-connect.py
    property string busyPath: ""
    property string error: ""

    function isPairing(d) {
        if (!d) return false;
        if (d.pairing) return true;
        return Boolean(d.dbusPath && root.busyPath === d.dbusPath && !d.paired);
    }

    function isConnecting(d) {
        if (!d) return false;
        return Boolean(d.dbusPath && root.busyPath === d.dbusPath && d.paired && !d.pairing);
    }

    function isEffectivelyConnected(d) {
        if (!d || !d.connected || !d.paired || d.pairing) return false;
        if (d.dbusPath && root.busyPath === d.dbusPath) return false;
        return true;
    }

    function activateDevice(d) {
        if (!d || !d.dbusPath) return;
        root.error = "";
        if (root.busyPath === d.dbusPath && connector.running) return;
        if (d.connected && d.paired && !d.pairing) {
            d.disconnect();
            return;
        }
        if (d.pairing) return;

        // Setting trusted clears BlueZ's Temporary flag so stopping discovery won't evict the device
        try { d.trusted = true; } catch (e) {}
        if (adapter && adapter.discovering) adapter.discovering = false;

        if (connector.running) connector.running = false;
        root.busyPath = d.dbusPath;
        connector.command = ["python3", root.btHelper, d.dbusPath];
        connector.running = true;
    }

    function forgetDevice(d) {
        if (!d) return;
        root.error = "";
        if (d.dbusPath && root.busyPath === d.dbusPath) {
            if (connector.running) connector.running = false;
            root.busyPath = "";
        }
        d.forget();
    }

    Process {
        id: connector
        stderr: StdioCollector {
            onStreamFinished: {
                const msg = text.trim();
                if (msg) root.error = msg;
            }
        }
        onExited: code => {
            if (code === 0) root.error = "";
            root.busyPath = "";
        }
    }

    function setOn(v) {
        root.error = "";
        if (!v && connector.running) {
            connector.running = false;
            root.busyPath = "";
        }
        if (adapter) adapter.enabled = v;
    }
    function scan(v) {
        root.error = "";
        if (adapter) adapter.discovering = v;
    }
    function deviceIcon(d) {
        const i = (d.icon || "").toLowerCase();
        if (i.includes("headset") || i.includes("headphone")) return "\uf025";
        if (i.includes("audio") || i.includes("speaker")) return "\uf028";
        if (i.includes("mouse")) return "\uf245";
        if (i.includes("keyboard")) return "\uf11c";
        if (i.includes("phone")) return "\uf10b";
        return "\uf293";
    }
}
