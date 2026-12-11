//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1

import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import QtQuick
import qs.config
import qs.services
import qs.modules

ShellRoot {
    Component.onCompleted: { void Clipboard.entries; void Keybinds.modifiedCount; void Actions.lidInhibited; }

    // desktop layer
    WallpaperLayer {}
    DesktopWidgets {}
    Bar {}
    Dock {}

    // overlay panels
    Launcher {}
    WorkspaceSwitcher {}
    Session {}
    ControlCenter {}
    NotificationCenter {}
    ClipboardPanel {}
    WallhavenBrowser {}
    Settings {}
    WidgetEditor {}
    ScreenshotOverlay {}

    // always-on
    NotificationPopups {}
    OsdPopup {}
    Lock {}
    PolkitAgent {}

    // `qs -c hyprshell ipc call shell <function> [args]` — used by Hyprland keybinds
    IpcHandler {
        target: "shell"
        function toggle(name: string): void { if (!Panels.locked) Panels.toggle(name); }
        function togglePage(name: string, page: string): void { if (!Panels.locked) Panels.toggle(name, page); }
        function open(name: string, page: string): void { if (!Panels.locked) Panels.open(name, page); }
        function close(): void { Panels.close(); }
        function switchWs(ws: int): void { if (!Panels.locked) Panels.switchWorkspace(ws); }
        function grab(name: string): string {
            if (Panels.locked) return "locked";
            if (!/^[a-zA-Z0-9_-]{1,32}$/.test(name)) return "invalid panel name";
            const runDir = Quickshell.env("XDG_RUNTIME_DIR");
            if (!runDir || !runDir.startsWith("/")) return "no secure runtime directory";
            return Panels.grab(name, runDir + "/hyprshell/hs-" + name + ".png");
        }
        function lock(): void { Actions.lock(); }
        function screenshot(mode: string): void { if (!Panels.locked) Screenshot.start(mode); }
        function record(): void { if (!Panels.locked) Recorder.toggle(); }
        function volume(action: string): void {
            const step = Math.max(1, Config.o.sliderScrollStep) / 100;
            if (action === "up") Audio.step(step);
            else if (action === "down") Audio.step(-step);
            else Audio.toggleMute();
        }
        function mic(): void { Audio.toggleMic(); }
        function brightness(action: string): void { Brightness.step(action === "up" ? 0.05 : -0.05); }
        function media(action: string): void {
            if (action === "next") Media.next();
            else if (action === "prev") Media.previous();
            else if (action === "stop") Media.stop();
            else Media.playPause();
        }
        function wallpaper(action: string): void {
            if (Panels.locked) return;
            if (action === "next") Wallpaper.next();
            else if (action === "prev") Wallpaper.previous();
            else Wallpaper.random();
        }
        function dnd(): void {
            const next = !Notifs.dnd;
            Notifs.setDnd(next);
            Osd.show("dnd", next ? "\uf1f6" : "\uf0f3", "Do Not Disturb", -1, next ? "On" : "Off", next);
        }
        function theme(): void {
            if (Panels.locked) return;
            const next = Theme.dark ? "light" : "dark";
            Config.o.themeMode = next;
            Osd.show("theme", next === "dark" ? "\uf186" : "\uf185", next === "dark" ? "Dark mode" : "Light mode", -1, "Appearance");
        }
        function powerProfile(): void {
            if (Panels.locked) return;
            const cur = PowerProfiles.profile;
            let next = PowerProfile.Balanced;
            if (cur === PowerProfile.PowerSaver) next = PowerProfile.Balanced;
            else if (cur === PowerProfile.Balanced) next = PowerProfiles.hasPerformanceProfile ? PowerProfile.Performance : PowerProfile.PowerSaver;
            else next = PowerProfile.PowerSaver;
            PowerProfiles.profile = next;
            const label = next === PowerProfile.PowerSaver ? "Power saver" : (next === PowerProfile.Performance ? "Performance" : "Balanced");
            const glyph = next === PowerProfile.PowerSaver ? "\uf06c" : (next === PowerProfile.Performance ? "\uf0e7" : "\uf24e");
            Osd.show("power", glyph, label, -1, "Power profile");
        }
    }
}
