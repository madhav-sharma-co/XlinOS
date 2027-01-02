#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
"""The installed disk as a normal computer sees it: screen and keyboard are the main console (QEMU + OVMF).

The first-boot setup is typed on the virtual PS/2 keyboard (QEMU monitor `sendkey`; a laptop keyboard uses the same
driver) and shown on the virtual screen (checked only for being drawn and changing, not read). The serial port then
proves the result: its login prompt appears only after the setup, and the typed passwords work there.
Passwords are random and never written to a log.

Usage: boot-screen.py DISK_IMAGE RESULT_DIR
"""
import codecs
import os
import re
import secrets
import shutil
import socket
import string
import struct
import subprocess
import sys
import threading
import time
import zlib

disk, outdir = sys.argv[1], sys.argv[2]
work = os.path.join(outdir, "screen-work")
os.makedirs(work, exist_ok=True)
run_img = os.path.join(work, "disk.img")
serial_path = os.path.join(work, "serial.sock")
monitor_path = os.path.join(work, "monitor.sock")
shot = os.path.join(work, "screen.ppm")

code = next((p for p in ("/usr/share/OVMF/OVMF_CODE_4M.fd", "/usr/share/OVMF/OVMF_CODE.fd") if os.path.exists(p)), None)
vars_src = next((p for p in ("/usr/share/OVMF/OVMF_VARS_4M.fd", "/usr/share/OVMF/OVMF_VARS.fd") if os.path.exists(p)), None)
if not code or not vars_src:
    sys.exit("OVMF not installed")
subprocess.run(["cp", "--sparse=always", disk, run_img], check=True)
vars_img = os.path.join(work, "vars.fd")
shutil.copy(vars_src, vars_img)
accel = "kvm" if os.access("/dev/kvm", os.W_OK) else "tcg"

fails = 0
secrets_used = {}
buf = ""


def redact(text):
    for name, value in secrets_used.items():
        text = text.replace(value, "<%s>" % name)
    return text


def say(line):
    print("XLINOS-SCREEN: " + redact(line), flush=True)


def check(what, ok, detail=""):
    global fails
    if ok:
        say("PASS " + what)
    else:
        fails += 1
        say("FAIL " + what + (" :: " + detail if detail else ""))
    return ok


def connect(path, limit=60):
    end = time.time() + limit
    while True:
        s = socket.socket(socket.AF_UNIX)
        try:
            s.connect(path)
            return s
        except OSError:
            s.close()
            if time.time() > end:
                raise
            time.sleep(0.5)


def read_serial(sock):
    global buf
    decoder = codecs.getincrementaldecoder("utf-8")("replace")
    while True:
        try:
            data = sock.recv(4096)
        except OSError:
            return
        if not data:
            return
        buf += decoder.decode(data)


def drain(sock):
    while True:
        try:
            if not sock.recv(4096):
                return
        except OSError:
            return


pos = 0


def expect(pattern, timeout):
    global pos
    end = time.time() + timeout
    while time.time() < end:
        m = re.compile(pattern).search(buf, pos)
        if m:
            pos = m.end()
            return True
        time.sleep(0.2)
    return False


def screen(monitor):
    """The pixels of the virtual screen now (PPM without its header), or b'' if it cannot be read."""
    if os.path.exists(shot):
        os.unlink(shot)
    monitor.sendall(("screendump %s\n" % shot).encode())
    for _ in range(50):
        time.sleep(0.1)
        try:
            data = open(shot, "rb").read()
        except OSError:
            continue
        head = re.match(rb"P6\s+(\d+)\s+(\d+)\s+255\s", data)
        if head and len(data) - head.end() == int(head.group(1)) * int(head.group(2)) * 3:
            return data[head.end():]
    return b""


def differs(a, b):
    """True when the screen changed by more than a blinking text cursor."""
    if len(a) != len(b):
        return True
    n = 0
    for i in range(0, len(a), 4096):
        if a[i:i + 4096] != b[i:i + 4096]:
            n += sum(x != y for x, y in zip(a[i:i + 4096], b[i:i + 4096]))
            if n > 600:
                return True
    return False


def settle_screen(monitor, quiet, limit):
    end = time.time() + limit
    last, since = screen(monitor), time.time()
    while time.time() < end:
        time.sleep(1)
        now = screen(monitor)
        if differs(last, now):
            last, since = now, time.time()
        elif time.time() - since >= quiet:
            break
    return last


KEYS = {" ": "spc", "-": "minus", ">": "shift-dot", "&": "shift-7"}  # characters QEMU names differently
MENU_COLOUR = bytes((0x1c, 0x22, 0x30))  # menu.items.bg.color of XDE
BAR_COLOUR = bytes((0x15, 0x1a, 0x24))  # the status bar of xde-shell


def logo_pixels(picture):
    """Pixels of the logo's bright blue; a text console has none."""
    return sum(1 for i in range(0, len(picture) - 2, 3)
               if picture[i + 2] > 200 and picture[i] < 90 and picture[i + 2] - picture[i + 1] > 60)


def watch_for_logo(monitor, png, proc, limit, until=None):
    """Look at the screen several times a second until the logo is there; keep that picture."""
    end = time.time() + limit
    while time.time() < end and proc.poll() is None:
        try:
            picture = screen(monitor)
        except OSError:
            return False
        if picture and logo_pixels(picture[:]) > 1500:
            save_png(monitor, png)
            return True
        if until and re.compile(until).search(buf, pos):
            return False
        time.sleep(0.1)
    return False


def press(monitor, key, wait=1.0):
    monitor.sendall(("sendkey %s\n" % key).encode())
    time.sleep(wait)


def colour_pixels(picture, colour):
    return sum(1 for i in range(0, len(picture) - 2, 3) if picture[i:i + 3] == colour)


def save_png(monitor, path):
    """Keep the virtual screen as a picture among the test results (no passwords are ever on it)."""
    picture = screen(monitor)
    if not picture:
        return
    with open(shot, "rb") as f:
        width, height = (int(n) for n in re.match(rb"P6\s+(\d+)\s+(\d+)", f.read(64)).groups())
    rows = b"".join(b"\0" + picture[y * width * 3:(y + 1) * width * 3] for y in range(height))

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b""))


def type_line(monitor, text):
    for ch in text:
        key = "shift-" + ch.lower() if ch.isupper() else KEYS.get(ch, ch)
        monitor.sendall(("sendkey %s\n" % key).encode())
        time.sleep(0.15)
    monitor.sendall(b"sendkey ret\n")


# terminal control sequences: colours and bracketed paste (CSI), and the OSC 3008 context marks that systemd's
# profile.d snippet writes around every command
CONTROL = re.compile(r"\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)|\x1b\[[0-9;?]*[ -/]*[@-~]")


def shell(sock, command, token, timeout=90):
    global pos
    start = pos
    sock.sendall(("%s; echo %s_$((1+1))\n" % (command, token)).encode())
    ok = expect(token + "_2", timeout)
    # only what follows the echoed command line: the prompt itself shows the privilege symbol
    return CONTROL.sub("", buf[start:pos].split("\x1b[?2004l", 1)[-1]) if ok else None


def main():
    alphabet = string.ascii_lowercase + string.digits
    name = "screenadmin"
    for key in ("sur_pw", "login_pw", "sus_pw"):
        secrets_used[key] = "".join(secrets.choice(alphabet) for _ in range(14))
    sur_pw, login_pw, sus_pw = (secrets_used[k] for k in ("sur_pw", "login_pw", "sus_pw"))

    command = [
        "qemu-system-x86_64", "-machine", "q35,accel=" + accel, "-cpu", "max", "-smp", "2", "-m", "4096",
        "-no-reboot", "-display", "none", "-vga", "virtio",
        "-monitor", "unix:%s,server=on,wait=off" % monitor_path,
        "-drive", "if=pflash,format=raw,readonly=on,file=" + code,
        "-drive", "if=pflash,format=raw,file=" + vars_img,
        "-drive", "if=none,id=d0,file=%s,format=raw" % run_img, "-device", "virtio-blk-pci,drive=d0",
        "-netdev", "user,id=n0", "-device", "virtio-net-pci,netdev=n0", "-device", "virtio-rng-pci",
        "-serial", "unix:%s,server=on,wait=off" % serial_path,
    ]

    def start():
        for path in (serial_path, monitor_path):
            if os.path.exists(path):
                os.unlink(path)
        machine = subprocess.Popen(command)
        serial, monitor = connect(serial_path), connect(monitor_path)
        threading.Thread(target=read_serial, args=(serial,), daemon=True).start()
        threading.Thread(target=drain, args=(monitor,), daemon=True).start()
        return machine, serial, monitor

    proc = None
    try:
        proc, ser, mon = start()
        # the normal entry starts quietly, so the screen, not the serial port, shows how far it is
        time.sleep(60)
        picture = settle_screen(mon, quiet=10, limit=600)
        check("something is drawn on the screen", bool(picture) and len(set(picture[::97])) > 1)
        check("no login prompt on the serial port before the setup is done", not re.search(r"login: ", buf))
        # an empty entry only makes the setup ask for the SUR password again: it shows the keyboard is read
        before = screen(mon)
        type_line(mon, "")
        time.sleep(3)
        check("a key press on the keyboard changes the screen", differs(before, screen(mon)))
        settle_screen(mon, quiet=3, limit=60)
        for answer in (sur_pw, sur_pw, name, login_pw, login_pw, sus_pw, sus_pw):
            type_line(mon, answer)
            settle_screen(mon, quiet=3, limit=90)

        check("the setup typed on the keyboard finishes and the serial login appears", expect(r"xlinos login: ", 420))
        check("the setup was not on the serial port", "FIRST-BOOT SETUP" not in buf)
        time.sleep(8)
        ser.sendall((name + "\n").encode())
        ok = expect(r"Password: ", 60)
        ser.sendall((login_pw + "\n").encode())
        ready = False
        for _ in range(15):
            ser.sendall(b"echo READY_$((20+22))\n")
            if expect(r"READY_42", 6):
                ready = True
                break
        check("the login password typed on the keyboard works", ok and ready)
        out = shell(ser, "cat /sys/class/tty/console/active; id -nG", "A1") or ""
        check("the screen (tty0) is the main console", re.search(r"ttyS0 tty0\s", out) is not None, repr(out[-200:]))
        check("the administrator is in xlin-admin", "xlin-admin" in out, repr(out[-200:]))
        ser.sendall(b"xlin sur login\n")
        ok = expect(r"SUR password: ", 60)
        ser.sendall((sur_pw + "\n").encode())
        out = shell(ser, "xlin prompt", "A2") or ""
        check("the SUR password typed on the keyboard works", ok and "!" in out.replace("xlin prompt", ""), repr(out[-200:]))
        # the desktop, started the way a person would: sign in on the screen and type its name
        for line in (name, login_pw, "xde -V >wm 2>&1"):
            type_line(mon, line)
            settle_screen(mon, quiet=3, limit=60)
        time.sleep(10)
        running = shell(ser, "pgrep -x xde >/dev/null && pgrep -x xde-shell >/dev/null && echo up_$((2+3))", "D1") or ""
        log = "" if "up_5" in running else (shell(ser, "tail -n 25 wm", "D2") or "")
        check("XDE starts on the screen, with its wallpaper and status bar", "up_5" in running, repr(log[-1500:]))
        bar = colour_pixels(settle_screen(mon, quiet=3, limit=60), BAR_COLOUR)
        check("the status bar is drawn on the screen", bar > 20000, "%d pixels of the bar colour" % bar)
        press(mon, "meta_l-spc", 3)
        pixels = colour_pixels(settle_screen(mon, quiet=3, limit=60), MENU_COLOUR)
        save_png(mon, os.path.join(outdir, "desktop.png"))
        check("the XlinOS menu is drawn on the screen", pixels > 4000,
              "%d pixels of the menu colour" % pixels)
        for key in ("down", "down", "ret"):  # Log out is the second entry
            press(mon, key)
        time.sleep(5)
        gone = shell(ser, "pgrep -x xde >/dev/null || pgrep -x xde-shell >/dev/null || echo gone_$((3+4))", "D3") or ""
        check("Log out in the menu closes the desktop", "up_5" in running and "gone_7" in gone, repr(gone[-200:]))
        ser.sendall(b"xlin system shutdown\n")
        seen = watch_for_logo(mon, os.path.join(outdir, "splash-shutdown.png"), proc, 300)
        check("the XlinOS logo is on the screen while the computer powers off", seen)
        try:
            proc.wait(timeout=300)
            check("the machine shuts down", True)
        except subprocess.TimeoutExpired:
            check("the machine shuts down", False)
            proc.kill()
            proc.wait()
        # started again: the setup is done, so the logo stays until the sign-in prompt
        proc, ser, mon = start()
        seen = watch_for_logo(mon, os.path.join(outdir, "splash-boot.png"), proc, 600, until=r"xlinos login: ")
        check("the XlinOS logo is on the screen while the computer powers on", seen)
        check("after the logo the sign-in prompt appears", expect(r"xlinos login: ", 420))
        time.sleep(5)
        after = settle_screen(mon, quiet=3, limit=60)
        check("the logo makes way for the sign-in screen", bool(after) and logo_pixels(after) < 100)
    finally:
        if proc is not None and proc.poll() is None:
            proc.kill()
            proc.wait()


try:
    main()
except Exception as err:  # keep the report honest
    fails += 1
    say("FAIL test driver error: %s: %s" % (type(err).__name__, err))
finally:
    log = redact(buf)
    with open(os.path.join(outdir, "screen-serial.log"), "w", encoding="utf-8") as f:
        f.write(log)
    try:
        os.unlink(run_img)
    except OSError:
        pass
    if fails:
        print("---- last 60 lines of the redacted serial transcript ----")
        print("\n".join(log.splitlines()[-60:]))
    say("DONE failures=%d" % fails)
    sys.exit(1 if fails else 0)
