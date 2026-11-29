pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick
import qs.config

// Wallpaper management: apply, list, slideshow, per-wallpaper custom accent colors, and dominant accent extraction.
Singleton {
    id: root
    property var files: []
    readonly property string current: Config.o.wallpaper
    readonly property string exts: "\\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' -o -iname '*.bmp' \\)"

    property string _extractTarget: ""
    property bool _extractAssignCustom: false

    function accentRawFor(wp) {
        if (!wp) return "";
        const map = Config.wallpaperAccents;
        const raw = (map && map[wp]) ? String(map[wp]).trim() : "";
        if (raw === "auto") return "auto";
        return /^#[0-9a-fA-F]{6}$/.test(raw) ? raw.toLowerCase() : "";
    }

    function isDefaultAccent(wp) {
        return accentRawFor(wp) === "";
    }

    function isExtractedAccent(wp) {
        return accentRawFor(wp) === "auto";
    }

    function manualAccentFor(wp) {
        const raw = accentRawFor(wp);
        return (raw !== "" && raw !== "auto") ? raw : "";
    }

    function customAccentFor(wp) {
        if (!wp) return "";
        const raw = accentRawFor(wp);
        if (raw === "auto") {
            const ext = (Config.wallpaperExtracted && Config.wallpaperExtracted[wp]) ? String(Config.wallpaperExtracted[wp]) : "";
            return /^#[0-9a-fA-F]{6}$/.test(ext) ? ext : (Config.o.wallpaperAccent || "#7aa2f7");
        }
        return raw;
    }

    function setCustomAccent(wp, hexColor) {
        if (!wp) return;
        const next = Object.assign({}, Config.wallpaperAccents || ({}));
        const clean = (hexColor || "").trim();
        if (clean === "") {
            delete next[wp];
            Config.o.wallpaperAccentsJson = JSON.stringify(next);
        } else if (clean === "auto") {
            next[wp] = "auto";
            Config.o.wallpaperAccentsJson = JSON.stringify(next);
            extract(wp, false);
        } else if (/^#[0-9a-fA-F]{6}$/.test(clean)) {
            next[wp] = clean.toLowerCase();
            Config.o.wallpaperAccentsJson = JSON.stringify(next);
        }
    }

    function refresh() {
        const dir = Config.o.wallpaperDir;
        if (!dir || !dir.startsWith("/")) return;
        lister.command = [
            "sh", "-c",
            "mkdir -p -- \"$1\" && find \"$1\" -maxdepth 2 -type f " + exts + " | sort",
            "sh", dir
        ];
        lister.running = true;
    }

    function apply(path) {
        if (!path) return;
        Config.o.wallpaper = path;
        const cached = (Config.wallpaperExtracted && Config.wallpaperExtracted[path])
            ? String(Config.wallpaperExtracted[path])
            : "";
        if (/^#[0-9a-fA-F]{6}$/.test(cached)) {
            Config.o.wallpaperAccent = cached;
        } else {
            extract(path);
        }
    }

    function extract(path, assignAsCustom) {
        if (!path) return;
        if (extractor.running) extractor.running = false;
        root._extractTarget = path;
        root._extractAssignCustom = !!assignAsCustom;
        extractor.command = ["python3", Quickshell.shellDir + "/scripts/accent.py", path];
        extractor.running = true;
    }

    function random() {
        if (!files.length) return;
        const others = files.filter(f => f !== current);
        apply((others.length ? others : files)[Math.floor(Math.random() * (others.length || files.length))]);
    }
    function next() {
        if (!files.length) return;
        const i = files.indexOf(current);
        apply(files[(i + 1) % files.length]);
    }
    function previous() {
        if (!files.length) return;
        const i = files.indexOf(current);
        apply(files[(i <= 0 ? files.length : i) - 1]);
    }

    Process {
        id: lister
        stdout: StdioCollector {
            onStreamFinished: {
                root.files = text.trim() ? text.trim().split("\n") : [];
                if (!Config.o.wallpaper) root.bootstrap();
            }
        }
    }
    Process {
        id: extractor
        stdout: StdioCollector {
            onStreamFinished: {
                const c = text.trim().toLowerCase();
                if (/^#[0-9a-f]{6}$/.test(c)) {
                    const target = root._extractTarget || Config.o.wallpaper;
                    if (target) {
                        const nextExt = Object.assign({}, Config.wallpaperExtracted || ({}));
                        nextExt[target] = c;
                        Config.o.wallpaperExtractedJson = JSON.stringify(nextExt);
                        if (target === Config.o.wallpaper) {
                            Config.o.wallpaperAccent = c;
                        }
                        if (root._extractAssignCustom) {
                            root.setCustomAccent(target, c);
                        }
                    } else {
                        Config.o.wallpaperAccent = c;
                    }
                }
                root._extractAssignCustom = false;
            }
        }
    }
    // Generates a neutral default wallpaper on first run so the shell never starts empty.
    Process { id: maker; onExited: root.refresh() }
    function bootstrap() {
        if (files.length) { apply(files[0]); return; }
        const dir = Config.o.wallpaperDir;
        if (!dir || !dir.startsWith("/")) return;
        const p = dir + "/default.png";
        maker.command = [
            "sh", "-c",
            "mkdir -p -- \"$1\" && [ ! -L \"$2\" ] && [ ! -L \"$2.part\" ] && " +
            "magick -size 2560x1440 gradient:'#2b2f4a-#6a3a6e' -attenuate 0.3 +noise Gaussian -blur 0x3 -depth 8 \"png:$2.part\" && mv -f -- \"$2.part\" \"$2\"",
            "sh", dir, p
        ];
        maker.running = true;
    }

    Timer {
        interval: Math.max(1, Config.o.slideshowMinutes) * 60000
        running: Config.o.slideshow
        repeat: true
        onTriggered: root.random()
    }
    Component.onCompleted: if (Config.loaded) refresh()
    Connections {
        target: Config
        function onLoadedChanged() {
            if (!Config.loaded) return;
            root.refresh();
            if (Config.o.wallpaper) {
                const cached = Config.wallpaperExtracted ? Config.wallpaperExtracted[Config.o.wallpaper] : "";
                if (!cached) root.extract(Config.o.wallpaper);
            }
        }
    }
}
