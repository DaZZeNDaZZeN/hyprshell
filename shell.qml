//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1

import Quickshell
import Quickshell.Io
import QtQuick
import qs.config
import qs.services
import qs.modules

ShellRoot {
    Component.onCompleted: { void Clipboard.entries; void Keybinds.modifiedCount; }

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
            if (action === "up") Audio.step(0.05);
            else if (action === "down") Audio.step(-0.05);
            else Audio.toggleMute();
        }
        function mic(): void { Audio.toggleMic(); }
        function brightness(action: string): void { Brightness.step(action === "up" ? 0.05 : -0.05); }
        function media(action: string): void {
            if (action === "next") Media.next();
            else if (action === "prev") Media.previous();
            else Media.playPause();
        }
        function wallpaper(action: string): void {
            if (Panels.locked) return;
            if (action === "next") Wallpaper.next(); else Wallpaper.random();
        }
    }
}
