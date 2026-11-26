pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick
import qs.config

// Text and image clipboard history. Watches the Wayland clipboard with wl-paste + clip-watch.sh.
// Persists encrypted in KWallet when available; otherwise keeps entries strictly in RAM.
Singleton {
    id: root
    property var entries: []        // [{type: "text"|"image", text, image, pinned, time}]
    property bool loaded: false
    property string backend: "ram"  // "kwallet" | "ram"
    property string ramDir: {
        const xdg = Quickshell.env("XDG_RUNTIME_DIR");
        return (xdg && xdg.startsWith("/")) ? (xdg + "/hyprshell") : "";
    }
    readonly property string watchScript: Qt.resolvedUrl("../scripts/clip-watch.sh").toString().replace("file://", "")
    readonly property string storeScript: Qt.resolvedUrl("../scripts/clip-store.sh").toString().replace("file://", "")

    function isSafeClipImage(imgPath) {
        if (!imgPath || !root.ramDir) return false;
        const prefix = root.ramDir + "/clip/";
        if (!imgPath.startsWith(prefix)) return false;
        return /^clip-[0-9a-f]{16}\.png$/.test(imgPath.slice(prefix.length));
    }

    function decodeEscapedUnicode(s) {
        if (!s || !/\\u[0-9a-fA-F]{4}/.test(s)) return s;
        try {
            return s.replace(/\\u([0-9a-fA-F]{4})/g, (_, hex) => String.fromCharCode(parseInt(hex, 16)));
        } catch (e) {
            return s;
        }
    }

    Process {
        id: loadProc
        running: true
        command: ["bash", root.storeScript, "load"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(text.trim());
                    if (res && res.backend) root.backend = res.backend;
                    if (res && typeof res.ramDir === "string" && res.ramDir.startsWith("/")) root.ramDir = res.ramDir;
                    const raw = (res && Array.isArray(res.entries)) ? res.entries : [];
                    root.entries = raw.filter(e => {
                        if (!e) return false;
                        if (e.type === "image") return root.isSafeClipImage(e.image);
                        if (!e.text || !e.text.trim()) return false;
                        if (e.text.startsWith("\u0089PNG") || e.text.includes("\ufffd")) return false;
                        if (/^<meta http-equiv="content-type".*<img /.test(e.text)) return false;
                        return true;
                    }).map(e => ({
                        type: e.type || (e.image ? "image" : "text"),
                        text: root.decodeEscapedUnicode(e.text || ""),
                        image: e.image || "",
                        pinned: !!e.pinned,
                        time: e.time || Date.now()
                    }));
                } catch (e) {}
                root.loaded = true;
            }
        }
        onExited: code => {
            if (!root.loaded) root.loaded = true;
        }
    }

    Process {
        id: saveProc
        property string payload: ""
        command: ["bash", root.storeScript, "save"]
        onStarted: {
            if (stdinEnabled) {
                saveProc.write(payload);
                payload = "";
                saveProc.stdinEnabled = false;
            }
        }
        onExited: payload = ""
    }

    Timer {
        id: saveTimer
        interval: 150
        onTriggered: {
            if (!root.loaded || root.backend !== "kwallet") return;
            if (saveProc.running) saveProc.running = false;
            saveProc.payload = JSON.stringify(root.entries);
            saveProc.stdinEnabled = true;
            saveProc.running = true;
        }
    }

    function persist() {
        if (!root.loaded || root.backend !== "kwallet") return;
        saveTimer.restart();
    }

    function cleanupImageFile(imgPath) {
        if (!root.isSafeClipImage(imgPath)) return;
        if (root.entries.some(e => e.type === "image" && e.image === imgPath)) return;
        Quickshell.execDetached(["rm", "-f", "--", imgPath]);
    }

    Process {
        id: textWatcher
        running: root.loaded
        command: ["wl-paste", "--type", "text", "--watch", "bash", root.watchScript, "text"]
        stdout: SplitParser {
            onRead: line => {
                let item = null;
                try { item = JSON.parse(line); } catch (e) { return; }
                if (item && item.text && item.text.trim()) root.add(root.decodeEscapedUnicode(item.text));
            }
        }
    }

    Process {
        id: imageWatcher
        running: root.loaded
        command: ["wl-paste", "--type", "image/png", "--watch", "bash", root.watchScript, "image"]
        stdout: SplitParser {
            onRead: line => {
                let item = null;
                try { item = JSON.parse(line); } catch (e) { return; }
                if (item && item.type === "image" && root.isSafeClipImage(item.image)) {
                    root.addImage(item.image, item.text || "Copied image");
                }
            }
        }
    }

    function add(t) {
        const old = root.entries.find(e => e.type !== "image" && e.text === t);
        let list = root.entries.filter(e => !(e.type !== "image" && e.text === t));
        list.unshift({ type: "text", text: t, image: "", pinned: old ? old.pinned : false, time: Date.now() });
        const pinned = list.filter(e => e.pinned);
        const unpinned = list.filter(e => !e.pinned);
        const rest = unpinned.slice(0, 100);
        const evicted = unpinned.slice(100);
        root.entries = pinned.concat(rest).sort((a, b) => (b.pinned - a.pinned) || (b.time - a.time));
        for (const ev of evicted) {
            if (ev.type === "image" && ev.image) root.cleanupImageFile(ev.image);
        }
        persist();
    }

    function addImage(imgPath, label) {
        if (!root.isSafeClipImage(imgPath)) return;
        const old = root.entries.find(e => e.type === "image" && e.image === imgPath);
        let list = root.entries.filter(e => !(e.type === "image" && e.image === imgPath));
        list.unshift({
            type: "image",
            text: label || ("Screenshot · " + imgPath.split("/").pop()),
            image: imgPath,
            pinned: old ? old.pinned : false,
            time: Date.now()
        });
        const pinned = list.filter(e => e.pinned);
        const unpinned = list.filter(e => !e.pinned);
        const rest = unpinned.slice(0, 100);
        const evicted = unpinned.slice(100);
        root.entries = pinned.concat(rest).sort((a, b) => (b.pinned - a.pinned) || (b.time - a.time));
        for (const ev of evicted) {
            if (ev.type === "image" && ev.image) root.cleanupImageFile(ev.image);
        }
        persist();
    }

    function copy(t) {
        if (typeof t === "object" && t !== null) {
            if (t.type === "image" && t.image) {
                if (!root.isSafeClipImage(t.image)) return;
                Quickshell.execDetached(["sh", "-c", "[ -f \"$1\" ] && [ ! -L \"$1\" ] && exec wl-copy --type image/png < \"$1\"", "sh", t.image]);
                return;
            }
            Quickshell.execDetached(["wl-copy", "--", t.text || ""]);
            return;
        }
        Quickshell.execDetached(["wl-copy", "--", String(t)]);
    }
    function remove(e) {
        root.entries = root.entries.filter(x => x !== e);
        if (e && e.type === "image" && e.image) root.cleanupImageFile(e.image);
        persist();
    }
    function togglePin(e) {
        e.pinned = !e.pinned;
        root.entries = root.entries.slice().sort((a, b) => (b.pinned - a.pinned) || (b.time - a.time));
        persist();
    }
    function clear() {
        const removed = root.entries.filter(e => !e.pinned && e.type === "image" && e.image);
        root.entries = root.entries.filter(e => e.pinned);
        for (const r of removed) root.cleanupImageFile(r.image);
        persist();
    }
}
