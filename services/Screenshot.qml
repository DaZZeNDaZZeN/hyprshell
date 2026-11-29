pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick
import qs.config
import qs.services

// State machine for the screenshot tool; captures fresh screen frame via grim before showing region selector.
Singleton {
    id: root
    property bool active: false
    property string mode: "region"     // region | screen | all | window
    property string screenName: ""
    property int freezeId: 0
    readonly property string runtimeDir: {
        const xdg = Quickshell.env("XDG_RUNTIME_DIR");
        return (xdg && xdg.startsWith("/")) ? (xdg + "/hyprshell") : (Config.dir + "/runtime");
    }
    readonly property string freezeFile: runtimeDir + "/hyprshell-freeze.png"

    function stamp() {
        const d = new Date(), p = n => ("0" + n).slice(-2);
        return d.getFullYear() + p(d.getMonth() + 1) + p(d.getDate()) + "-" + p(d.getHours()) + p(d.getMinutes()) + p(d.getSeconds());
    }

    function start(mode, closePanel) {
        if (Panels.locked) return;
        root.mode = mode ?? "region";
        root.screenName = root.mode === "all" ? "" : Panels.focusedScreen();
        const shouldClose = !!closePanel && mode !== "debug";
        if (shouldClose && Panels.active !== "") Panels.close();
        delay.interval = shouldClose ? 320 : 20;
        delay.restart();
    }

    function cancel() { active = false; }

    Timer {
        id: delay
        interval: 20
        onTriggered: {
            if (Panels.locked) return;
            if (!freezeProc.running) freezeProc.running = true;
        }
    }

    Process {
        id: freezeProc
        command: [
            "sh", "-c",
            "umask 077 && mkdir -p -m 700 -- \"$1\" && [ ! -L \"$1\" ] && [ -O \"$1\" ] && chmod 700 -- \"$1\" && " +
            "rm -f -- \"$2\" && [ ! -e \"$2\" ] && " +
            "if [ \"$4\" = \"window\" ]; then " +
            "  geom=$({ hyprctl monitors -j; hyprctl activewindow -j; } | jq -rs '.[0] as $ms | .[1] as $w | select($w.mapped == true and $w.size[0] > 0 and $w.size[1] > 0) | ($ms | map(.x) | min) as $minx | ($ms | map(.y) | min) as $miny | ($ms | map(.x + (.width / .scale)) | max | floor) as $maxx | ($ms | map(.y + (.height / .scale)) | max | floor) as $maxy | ([ $w.at[0], $minx ] | max) as $x1 | ([ $w.at[1], $miny ] | max) as $y1 | ([ $w.at[0] + $w.size[0], $maxx ] | min) as $x2 | ([ $w.at[1] + $w.size[1], $maxy ] | min) as $y2 | select($x2 > $x1 and $y2 > $y1) | \"\\($x1),\\($y1) \\($x2 - $x1)x\\($y2 - $y1)\"'); " +
            "  [ -n \"$geom\" ] || exit 1; " +
            "  exec grim -g \"$geom\" -- \"$2\"; " +
            "elif [ -n \"$3\" ]; then exec grim -o \"$3\" -- \"$2\"; " +
            "else exec grim -- \"$2\"; fi",
            "sh", root.runtimeDir, root.freezeFile, root.screenName, root.mode
        ]
        onExited: (code) => {
            if (code !== 0 || Panels.locked) return;
            root.freezeId++;
            if (root.mode === "region") {
                root.active = true;
            } else {
                const dir = Config.home + "/Pictures/Screenshots";
                const outFile = root.mode === "debug" ? (root.runtimeDir + "/hs-debug.png") : (dir + "/screenshot-" + root.stamp() + ".png");
                Quickshell.execDetached([
                    "sh", "-c",
                    "umask 077 && mkdir -p -- \"$1\" && [ ! -L \"$3\" ] && cp -- \"$2\" \"$3\" && " +
                    "if [ \"$4\" != \"debug\" ]; then wl-copy --type image/png < \"$3\" && notify-send -a Screenshot -i \"$3\" 'Screenshot saved' \"$3\"; fi",
                    "sh", dir, root.freezeFile, outFile, root.mode
                ]);
            }
        }
    }
}
