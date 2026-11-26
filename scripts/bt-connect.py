#!/usr/bin/env python3
"""Pair, trust, and connect BlueZ profiles (A2DP/HFP/AVRCP/HID) for a Bluetooth device.

Usage: bt-connect.py /org/bluez/hciX/dev_XX_XX_XX_XX_XX_XX

Why this exists:
1. BlueZ opens a temporary HCI ACL link during Pair() (setting Device1.Connected = True
   before Paired = True and with zero audio profiles attached). Quickshell's
   BluetoothDevice.connect() skips org.bluez.Device1.Connect() whenever Connected is True,
   leaving newly paired headphones stuck without A2DP/HFP profiles.
2. Many TWS earbuds/headphones briefly drop the pairing ACL link ~0.3-1.5s after bonding
   before accepting incoming A2DP connections, or initiate A2DP themselves and require
   Trusted = True / Agent1 AuthorizeService approval.
"""
import os
import re
import signal
import subprocess
import sys
import time

import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

PATH_RE = re.compile(r"^/org/bluez/hci\d+/dev_(?:[0-9A-F]{2}_){5}[0-9A-F]{2}$", re.I)
A2DP_SINK_UUID = "0000110b-0000-1000-8000-00805f9b34fb"
AUDIO_UUID_PREFIXES = (
    "0000110b-",  # A2DP AudioSink
    "0000110a-",  # A2DP AudioSource
    "0000111e-",  # Handsfree (HFP)
    "00001108-",  # Headset (HSP)
    "0000184e-",  # LE Audio Stream Control
    "00001853-",  # LE Audio Common Audio
)


class Rejected(dbus.DBusException):
    _dbus_error_name = "org.bluez.Error.Rejected"


class ScopedPairAgent(dbus.service.Object):
    """BlueZ Agent1 that only authorizes pairing/service requests for the target device."""

    def __init__(self, bus: dbus.Bus, object_path: str, target_dev_path: str):
        super().__init__(bus, object_path)
        self.target = target_dev_path

    def _check_target(self, device: str) -> None:
        if str(device) != self.target:
            raise Rejected("Device is not the active pairing target")

    @dbus.service.method("org.bluez.Agent1", in_signature="", out_signature="")
    def Release(self):
        pass

    @dbus.service.method("org.bluez.Agent1", in_signature="os", out_signature="")
    def AuthorizeService(self, device, uuid):
        self._check_target(device)

    @dbus.service.method("org.bluez.Agent1", in_signature="ou", out_signature="")
    def RequestConfirmation(self, device, passkey):
        self._check_target(device)

    @dbus.service.method("org.bluez.Agent1", in_signature="o", out_signature="")
    def RequestAuthorization(self, device):
        self._check_target(device)

    @dbus.service.method("org.bluez.Agent1", in_signature="", out_signature="")
    def Cancel(self):
        pass


def clean_dbus_error(err: Exception) -> str:
    msg = getattr(err, "get_dbus_message", lambda: "")() or str(err)
    msg = msg.strip()
    if msg == "br-connection-page-timeout":
        return "Bluetooth device did not respond (out of range or off)."
    if msg in ("br-connection-canceled", "le-connection-abort-by-local"):
        return "Bluetooth connection was interrupted."
    if msg == "Authentication Failed":
        return "Bluetooth pairing authentication failed."
    return msg or "Failed to connect Bluetooth device."


def main() -> int:
    if len(sys.argv) != 2:
        sys.stderr.write("Usage: bt-connect.py /org/bluez/hciX/dev_XX_...\n")
        return 2

    dev_path = sys.argv[1]
    if not PATH_RE.match(dev_path):
        sys.stderr.write("Invalid BlueZ device path.\n")
        return 2

    mac_underscored = dev_path.rsplit("/dev_", 1)[1]

    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    try:
        bus = dbus.SystemBus()
    except Exception as exc:
        sys.stderr.write(f"Cannot connect to system D-Bus: {exc}\n")
        return 1

    mgr = dbus.Interface(bus.get_object("org.bluez", "/"), "org.freedesktop.DBus.ObjectManager")
    if dbus.ObjectPath(dev_path) not in mgr.GetManagedObjects():
        sys.stderr.write("Bluetooth device is no longer available.\n")
        return 1

    dev_obj = bus.get_object("org.bluez", dev_path)
    dev_iface = dbus.Interface(dev_obj, "org.bluez.Device1")
    dev_props = dbus.Interface(dev_obj, "org.freedesktop.DBus.Properties")

    agent_path = f"/org/hyprshell/bt_agent_{os.getpid()}"
    agent = None
    agent_mgr = None
    agent_registered = False
    try:
        agent = ScopedPairAgent(bus, agent_path, dev_path)
        agent_mgr = dbus.Interface(bus.get_object("org.bluez", "/org/bluez"), "org.bluez.AgentManager1")
        agent_mgr.RegisterAgent(dbus.ObjectPath(agent_path), "NoInputNoOutput")
        agent_registered = True
        try:
            agent_mgr.RequestDefaultAgent(dbus.ObjectPath(agent_path))
        except dbus.DBusException:
            pass
    except dbus.DBusException:
        pass

    loop = GLib.MainLoop()
    state = {
        "rc": 1,
        "err": "",
        "connect_attempted": False,
        "tried_a2dp_profile": False,
        "connect_deadline": 0.0,
        "last_err": "",
    }

    def finish(rc: int, err: str = "") -> bool:
        state["rc"] = rc
        state["err"] = err
        if loop.is_running():
            loop.quit()
        return False

    for sig in (signal.SIGTERM, signal.SIGINT):
        signal.signal(sig, lambda *_: finish(1, ""))

    def set_trusted_and_unblocked() -> None:
        for prop, val in (("Trusted", True), ("Blocked", False)):
            try:
                dev_props.Set("org.bluez.Device1", prop, dbus.Boolean(val))
            except dbus.DBusException:
                pass

    def has_pipewire_card() -> bool:
        try:
            res = subprocess.run(
                ["pactl", "list", "cards", "short"],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                text=True,
                timeout=1.5,
            )
            return res.returncode == 0 and mac_underscored.lower() in res.stdout.lower()
        except Exception:
            return False

    def inspect_status() -> dict:
        try:
            objs = mgr.GetManagedObjects()
        except dbus.DBusException:
            return {"exists": False}

        ifaces = objs.get(dbus.ObjectPath(dev_path))
        if not ifaces or "org.bluez.Device1" not in ifaces:
            return {"exists": False}

        d = ifaces["org.bluez.Device1"]
        paired = bool(d.get("Paired", False))
        connected = bool(d.get("Connected", False))
        resolved = bool(d.get("ServicesResolved", False))
        icon = str(d.get("Icon", "")).lower()
        uuids = [str(u).lower() for u in d.get("UUIDs", [])]

        has_a2dp_sink = any(u.startswith("0000110b-") for u in uuids)
        is_audio = (
            has_a2dp_sink
            or "audio" in icon
            or "headset" in icon
            or "headphone" in icon
            or any(u.startswith(AUDIO_UUID_PREFIXES) for u in uuids)
        )
        prefix = dev_path + "/"
        has_transport = any(
            str(p).startswith(prefix) and "org.bluez.MediaTransport1" in child_ifaces
            for p, child_ifaces in objs.items()
        )
        mc_connected = bool(ifaces.get("org.bluez.MediaControl1", {}).get("Connected", False))

        ready = False
        if paired and connected:
            if has_a2dp_sink:
                ready = has_transport or (state["tried_a2dp_profile"] and (mc_connected or has_pipewire_card()))
            elif is_audio:
                ready = has_transport or mc_connected or has_pipewire_card()
            else:
                ready = state["connect_attempted"]

        return {
            "exists": True,
            "paired": paired,
            "connected": connected,
            "resolved": resolved,
            "uuids": uuids,
            "is_audio": is_audio,
            "has_a2dp_sink": has_a2dp_sink,
            "has_transport": has_transport,
            "mc_connected": mc_connected,
            "ready": ready,
        }

    def verify_stable_and_finish() -> bool:
        st = inspect_status()
        if not st.get("exists"):
            return finish(1, "Bluetooth device disappeared.")
        if st.get("ready"):
            return finish(0)
        # Device dropped link right after connecting (post-pair reset); resume connect loop
        schedule_connect(350)
        return False

    def poll_after_connect(wait_until: float) -> None:
        def _tick() -> bool:
            st = inspect_status()
            if not st.get("exists"):
                return finish(1, "Bluetooth device disappeared.")
            if st.get("ready"):
                GLib.timeout_add(400, verify_stable_and_finish)
                return False
            if time.monotonic() < wait_until and st.get("connected"):
                return True
            # Still ACL-connected with A2DP UUID known, but MediaTransport1 hasn't come up yet
            if (
                st.get("connected")
                and st.get("has_a2dp_sink")
                and not st.get("has_transport")
                and not state["tried_a2dp_profile"]
            ):
                state["tried_a2dp_profile"] = True
                dev_iface.ConnectProfile(
                    A2DP_SINK_UUID,
                    reply_handler=lambda: poll_after_connect(time.monotonic() + 1.8),
                    error_handler=lambda e: schedule_connect(500, clean_dbus_error(e)),
                    timeout=10.0,
                )
                return False
            schedule_connect(500)
            return False

        GLib.timeout_add(180, _tick)

    def do_connect() -> bool:
        st = inspect_status()
        if not st.get("exists"):
            return finish(1, "Bluetooth device disappeared.")
        if st.get("ready"):
            GLib.timeout_add(400, verify_stable_and_finish)
            return False
        if time.monotonic() >= state["connect_deadline"]:
            if st.get("connected") and (not st.get("is_audio") or st.get("mc_connected") or st.get("has_transport")):
                return finish(0)
            return finish(1, state["last_err"] or "Timed out connecting Bluetooth device profiles.")

        set_trusted_and_unblocked()
        state["connect_attempted"] = True

        def on_ok() -> None:
            poll_after_connect(time.monotonic() + 1.6)

        def on_err(err: dbus.DBusException) -> None:
            name = err.get_dbus_name() if hasattr(err, "get_dbus_name") else ""
            state["last_err"] = clean_dbus_error(err)
            cur = inspect_status()
            if cur.get("ready"):
                GLib.timeout_add(400, verify_stable_and_finish)
                return
            if name == "org.bluez.Error.AlreadyConnected":
                poll_after_connect(time.monotonic() + 1.2)
                return
            if name == "org.bluez.Error.InProgress":
                poll_after_connect(time.monotonic() + 1.4)
                return
            schedule_connect(650, state["last_err"])

        dev_iface.Connect(reply_handler=on_ok, error_handler=on_err, timeout=12.0)
        return False

    def schedule_connect(delay_ms: int, err_msg: str = "") -> None:
        if err_msg:
            state["last_err"] = err_msg
        if time.monotonic() >= state["connect_deadline"]:
            st = inspect_status()
            if st.get("ready") or (
                st.get("connected") and (not st.get("is_audio") or st.get("mc_connected") or st.get("has_transport"))
            ):
                finish(0)
            else:
                finish(1, state["last_err"] or "Failed to connect Bluetooth device.")
            return
        GLib.timeout_add(delay_ms, do_connect)

    def start_connect_phase() -> None:
        set_trusted_and_unblocked()
        sdp_started = time.monotonic()
        sdp_deadline = sdp_started + 3.0

        def _wait_sdp() -> bool:
            st = inspect_status()
            if not st.get("exists"):
                return finish(1, "Bluetooth device disappeared.")
            elapsed = time.monotonic() - sdp_started
            if (
                st.get("resolved")
                or (len(st.get("uuids", [])) > 0 and elapsed >= 0.35)
                or not st.get("connected")
                or time.monotonic() >= sdp_deadline
            ):
                state["connect_deadline"] = time.monotonic() + 18.0
                # Short settle if ACL just dropped, otherwise connect immediately
                GLib.timeout_add(50 if st.get("connected") else 300, do_connect)
                return False
            return True

        GLib.timeout_add(120, _wait_sdp)

    def wait_pair_in_progress(deadline: float) -> None:
        def _poll() -> bool:
            st = inspect_status()
            if not st.get("exists"):
                return finish(1, "Bluetooth device disappeared during pairing.")
            if st.get("paired"):
                start_connect_phase()
                return False
            if time.monotonic() >= deadline:
                return finish(1, "Bluetooth pairing timed out.")
            return True

        GLib.timeout_add(250, _poll)

    def start() -> bool:
        set_trusted_and_unblocked()
        st = inspect_status()
        if not st.get("exists"):
            return finish(1, "Bluetooth device is unavailable.")
        if st.get("paired"):
            start_connect_phase()
            return False

        def on_pair_ok() -> None:
            start_connect_phase()

        def on_pair_err(err: dbus.DBusException) -> None:
            name = err.get_dbus_name() if hasattr(err, "get_dbus_name") else ""
            cur = inspect_status()
            if cur.get("paired") or name == "org.bluez.Error.AlreadyExists":
                start_connect_phase()
                return
            if name == "org.bluez.Error.InProgress":
                wait_pair_in_progress(time.monotonic() + 25.0)
                return
            finish(1, clean_dbus_error(err))

        dev_iface.Pair(reply_handler=on_pair_ok, error_handler=on_pair_err, timeout=30.0)
        return False

    GLib.idle_add(start)
    try:
        loop.run()
    finally:
        if agent_registered and agent_mgr is not None:
            try:
                agent_mgr.UnregisterAgent(dbus.ObjectPath(agent_path))
            except Exception:
                pass
        if agent is not None:
            try:
                agent.remove_from_connection()
            except Exception:
                pass

    if state["rc"] != 0 and state["err"]:
        sys.stderr.write(state["err"] + "\n")
    return state["rc"]


if __name__ == "__main__":
    sys.exit(main())
