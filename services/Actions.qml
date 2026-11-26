pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick
import qs.config
import qs.services

// Session actions shared by the launcher, session panel and lock screen.
Singleton {
    id: root
    property string _pendingSleepCmd: ""

    function lock() { Panels.close(); Panels.locked = true; }
    function logout() { Quickshell.execDetached(["sh", "-c", "command -v hyprshutdown >/dev/null 2>&1 && hyprshutdown || hyprctl dispatch 'hl.dsp.exit()'"]); }

    function _sleepWithLock(subcmd) {
        if (Config.o.lockOnSuspend && !Panels.locked) {
            lock();
            _pendingSleepCmd = subcmd;
            sleepDelay.restart();
        } else {
            Quickshell.execDetached(["systemctl", subcmd]);
        }
    }
    function suspend() { _sleepWithLock("suspend"); }
    function hibernate() { _sleepWithLock("hibernate"); }
    function reboot() { Quickshell.execDetached(["systemctl", "reboot"]); }
    function poweroff() { Quickshell.execDetached(["systemctl", "poweroff"]); }

    Timer {
        id: sleepDelay
        interval: 150
        onTriggered: {
            if (root._pendingSleepCmd) {
                const c = root._pendingSleepCmd;
                root._pendingSleepCmd = "";
                Quickshell.execDetached(["systemctl", c]);
            }
        }
    }

    // Watch systemd-logind PrepareForSleep(true) so lid close / external `systemctl suspend` also locks the screen.
    Process {
        id: sleepWatcher
        running: true
        command: ["gdbus", "monitor", "--system", "--dest", "org.freedesktop.login1", "--object-path", "/org/freedesktop/login1"]
        stdout: SplitParser {
            onRead: line => {
                if (Config.o.lockOnSuspend && !Panels.locked && line.includes("PrepareForSleep") && line.includes("true")) {
                    root.lock();
                }
            }
        }
    }
}
