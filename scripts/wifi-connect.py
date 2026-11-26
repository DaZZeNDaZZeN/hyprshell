#!/usr/bin/env python3
"""Connect to a Wi-Fi network via nmcli without exposing the password in argv (/proc/<pid>/cmdline).

Usage: wifi-connect.py <ssid> [--with-password]
When --with-password is set, the passphrase is read from stdin (single line).
"""
import errno
import os
import pty
import re
import select
import subprocess
import sys
import time


def strip_ansi(s: str) -> str:
    return re.sub(r"\x1b\[[0-9;]*[A-Za-z]", "", s)


def main() -> int:
    if len(sys.argv) < 2:
        sys.stderr.write("Missing SSID\n")
        return 2

    ssid = sys.argv[1]
    if not ssid or "\x00" in ssid:
        sys.stderr.write("Invalid SSID\n")
        return 2

    with_pw = len(sys.argv) > 2 and sys.argv[2] == "--with-password"
    password = ""
    if with_pw:
        password = sys.stdin.readline().rstrip("\r\n")
        if "\x00" in password:
            sys.stderr.write("Invalid password\n")
            return 2

    if not password:
        res = subprocess.run(
            ["nmcli", "dev", "wifi", "connect", "--", ssid],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            text=True,
            timeout=35,
        )
        if res.returncode != 0 and res.stderr.strip():
            sys.stderr.write(res.stderr.strip() + "\n")
        return res.returncode

    master_fd, slave_fd = pty.openpty()
    proc = None
    try:
        proc = subprocess.Popen(
            ["nmcli", "--ask", "dev", "wifi", "connect", "--", ssid],
            stdin=slave_fd,
            stdout=slave_fd,
            stderr=slave_fd,
            close_fds=True,
        )
        os.close(slave_fd)
        slave_fd = -1

        output = bytearray()
        sent_pw = False
        prompt_count = 0
        deadline = time.monotonic() + 35.0

        while time.monotonic() < deadline:
            rlist, _, _ = select.select([master_fd], [], [], 0.2)
            if rlist:
                try:
                    chunk = os.read(master_fd, 4096)
                except OSError as exc:
                    if exc.errno == errno.EIO:
                        break
                    raise
                if not chunk:
                    break
                output.extend(chunk)
                text_so_far = strip_ansi(output.decode("utf-8", errors="replace"))
                # Detect nmcli password prompt ("Password:" / "Passphrase:" / "(802-11-wireless-security.psk):")
                if re.search(r"(?:password|passphrase|psk|wep-key)[^:\n]*:\s*$", text_so_far, re.I):
                    prompt_count += 1
                    if not sent_pw:
                        os.write(master_fd, (password + "\n").encode("utf-8"))
                        sent_pw = True
                        output.clear()
                    elif prompt_count >= 2:
                        # Second prompt means first password was rejected; abort cleanly
                        proc.terminate()
                        sys.stderr.write("Authentication failed or invalid Wi-Fi password.\n")
                        return 1
            if proc.poll() is not None:
                break

        if proc.poll() is None:
            proc.terminate()
            sys.stderr.write("Connection timed out.\n")
            return 1

        rc = proc.wait(timeout=3)
        if rc != 0:
            cleaned = []
            for line in strip_ansi(output.decode("utf-8", errors="replace")).splitlines():
                s = line.strip()
                if not s or password in s:
                    continue
                if re.search(r"(?:password|passphrase|psk)[^:]*:\s*$", s, re.I):
                    continue
                cleaned.append(s)
            if cleaned:
                sys.stderr.write(cleaned[-1] + "\n")
            else:
                sys.stderr.write("Failed to connect to Wi-Fi network.\n")
        return rc
    finally:
        if slave_fd >= 0:
            try:
                os.close(slave_fd)
            except OSError:
                pass
        try:
            os.close(master_fd)
        except OSError:
            pass
        if proc is not None and proc.poll() is None:
            try:
                proc.kill()
            except Exception:
                pass


if __name__ == "__main__":
    sys.exit(main())
