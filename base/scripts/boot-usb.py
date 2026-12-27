#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
"""The installer USB stick end to end (QEMU + OVMF): the stick is a USB disk, the computer's disk a blank NVMe disk.

Boot A: the default entry, installer on the screen; "p" typed on the virtual keyboard powers off, the disk untouched.
Boot B: the serial entry; a whole installation, including the refusals (the stick itself, a wrong name).
Boot C: the firmware starts the boot menu entry (stick still in); the first-boot setup is completed.
Boot D: the NVMe disk's recovery entry accepts the recovery key the installer showed.
The recovery key is never written to a saved log.

Usage: boot-usb.py USB_IMAGE RESULT_DIR
"""
import codecs
import os
import re
import secrets
import shutil
import socket
import subprocess
import sys
import threading
import time

stick, outdir = sys.argv[1], sys.argv[2]
work = os.path.join(outdir, "usb-work")
os.makedirs(work, exist_ok=True)
usb_img = os.path.join(work, "usb.img")
disk_img = os.path.join(work, "disk.img")
serial_path = os.path.join(work, "serial.sock")
monitor_path = os.path.join(work, "monitor.sock")
shot = os.path.join(work, "screen.ppm")
ESP = "@@1048576"  # the first partition starts at 1 MiB

code = next((p for p in ("/usr/share/OVMF/OVMF_CODE_4M.fd", "/usr/share/OVMF/OVMF_CODE.fd") if os.path.exists(p)), None)
vars_src = next((p for p in ("/usr/share/OVMF/OVMF_VARS_4M.fd", "/usr/share/OVMF/OVMF_VARS.fd") if os.path.exists(p)), None)
if not code or not vars_src:
    sys.exit("OVMF not installed")
subprocess.run(["cp", "--sparse=always", stick, usb_img], check=True)
with open(disk_img, "wb") as f:
    f.truncate(8 * 1024**3)
accel = "kvm" if os.access("/dev/kvm", os.W_OK) else "tcg"
print("QEMU acceleration:", accel, flush=True)

fails = 0
secrets_seen = {}
transcript = []
KEY_RE = r"\n    ([0-9A-Z]{5}(?:-[0-9A-Z]{5}){4}-[0-9A-Z])\r?\n"


def redact(text):
    for name, value in secrets_seen.items():
        text = text.replace(value, "<%s>" % name)
    return re.sub(r"[0-9A-Z]{5}(-[0-9A-Z]{5}){4}-[0-9A-Z]", "<key>", text)


def say(line):
    print("XLINOS-USB: " + redact(line), flush=True)


def check(what, ok, detail=""):
    global fails
    if ok:
        say("PASS " + what)
    else:
        fails += 1
        say("FAIL " + what + (" :: " + detail if detail else ""))
    return ok


def need(what, ok, detail=""):
    """A step the rest of the test cannot go on without."""
    if not check(what, ok, detail):
        raise RuntimeError("cannot continue after: " + what)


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


def disk_untouched():
    return os.stat(disk_img).st_blocks == 0


class Machine:
    """One boot. Unless kept, the firmware settings are fresh, as on a computer that never saw this system."""

    def __init__(self, with_stick, keep_settings=False, stick_first=True):
        vars_img = os.path.join(work, "vars.fd")
        if not keep_settings:
            shutil.copy(vars_src, vars_img)
        for p in (serial_path, monitor_path):
            if os.path.exists(p):
                os.unlink(p)
        cmd = ["qemu-system-x86_64", "-machine", "q35,accel=" + accel, "-cpu", "max", "-smp", "2", "-m", "4096",
               "-no-reboot", "-display", "none",
               "-monitor", "unix:%s,server=on,wait=off" % monitor_path,
               "-serial", "unix:%s,server=on,wait=off" % serial_path,
               "-drive", "if=pflash,format=raw,readonly=on,file=" + code,
               "-drive", "if=pflash,format=raw,file=" + vars_img,
               "-drive", "if=none,id=nv,file=%s,format=raw" % disk_img,
               "-device", "nvme,drive=nv,serial=XLIN0001",
               "-netdev", "user,id=n0", "-device", "virtio-net-pci,netdev=n0", "-device", "virtio-rng-pci"]
        if with_stick:
            cmd += ["-device", "qemu-xhci,id=xhci", "-drive", "if=none,id=stick,file=%s,format=raw" % usb_img,
                    "-device", "usb-storage,bus=xhci.0,drive=stick,removable=on" + (",bootindex=0" if stick_first else "")]
        self.proc = subprocess.Popen(cmd)
        self.buf, self.pos = "", 0
        self.ser = connect(serial_path)
        self.mon = connect(monitor_path)
        for target in (self._read_serial, self._drain_monitor):
            threading.Thread(target=target, daemon=True).start()

    def _read_serial(self):
        decoder = codecs.getincrementaldecoder("utf-8")("replace")
        while True:
            try:
                data = self.ser.recv(4096)
            except OSError:
                return
            if not data:
                return
            self.buf += decoder.decode(data)

    def _drain_monitor(self):
        while True:
            try:
                if not self.mon.recv(4096):
                    return
            except OSError:
                return

    def expect(self, pattern, timeout):
        rx = re.compile(pattern)
        end = time.time() + timeout
        while time.time() < end:
            m = rx.search(self.buf, self.pos)
            if m:
                self.pos = m.end()
                return m
            if self.proc.poll() is not None:
                time.sleep(1)
                return rx.search(self.buf, self.pos)
            time.sleep(0.2)
        return None

    def send(self, text):
        self.ser.sendall(text.encode())

    def keys(self, *names):
        for k in names:
            self.mon.sendall(("sendkey %s\n" % k).encode())
            time.sleep(0.2)

    def screen(self):
        if os.path.exists(shot):
            os.unlink(shot)
        self.mon.sendall(("screendump %s\n" % shot).encode())
        for _ in range(50):
            time.sleep(0.1)
            try:
                with open(shot, "rb") as f:
                    data = f.read()
            except OSError:
                continue
            head = re.match(rb"P6\s+(\d+)\s+(\d+)\s+255\s", data)
            if head and len(data) - head.end() == int(head.group(1)) * int(head.group(2)) * 3:
                return data[head.end():]
        return b""

    def ended(self, timeout):
        try:
            self.proc.wait(timeout=timeout)
            return True
        except subprocess.TimeoutExpired:
            return False

    def stop(self):
        if self.proc.poll() is None:
            self.proc.kill()
            self.proc.wait()
        transcript.append(self.buf)


def esp_flag(image, name, on):
    target = image + ESP
    if on:
        flag = os.path.join(work, "flag")
        open(flag, "w").close()
        subprocess.run(["mcopy", "-o", "-i", target, flag, "::/" + name], check=True)
    else:
        subprocess.run(["mdel", "-i", target, "::/" + name], check=True)


def screen_boot():
    m = Machine(with_stick=True)
    try:
        need("boot A: the kernel starts from the USB stick", m.expect(r"Run /usr/lib/systemd/systemd as init", 900))
        time.sleep(60)
        check("boot A: something is drawn on the screen", len(set(m.screen()[::97])) > 1)
        # "p" = power off. Keys typed before the installer reads them are lost, so try a few times.
        for _ in range(8):
            m.keys("p", "ret")
            if m.ended(45):
                break
        check("boot A: the installer on the screen reads the keyboard and powers off", m.proc.poll() is not None)
        check("boot A: the installer was not on the serial port", "XlinOS INSTALLER" not in m.buf)
        check("boot A: the computer's disk was not touched", disk_untouched())
    finally:
        m.stop()


def choose(m, number, hostname):
    m.send(number + "\n")
    need("the installer asks for a computer name", m.expect(r"Name for this computer \[xlinos\]: ", 120))
    m.send(hostname + "\n")


def install_boot():
    esp_flag(usb_img, "xlinos.serial", True)
    m = Machine(with_stick=True)
    try:
        need("boot B: the installer starts", m.expect(r"XlinOS INSTALLER", 900))
        got = m.expect(r"Disk number \(r = look again, p = power off\): ", 180)
        need("boot B: it asks for a disk", got)
        listing = m.buf
        check("boot B: the USB stick itself is not offered",
              re.search(r"-\s+/dev/sd[a-z]\s[^\n]*not offered: booted from", listing) is not None, repr(listing[-600:]))
        number = re.search(r"(\d+)\)\s+/dev/nvme0n1\s", listing)
        need("boot B: the computer's NVMe disk is offered", number, repr(listing[-600:]))
        number = number.group(1)
        m.send("9\n")
        need("a number that is not in the list asks again", m.expect(r"Disk number [^\n]*: ", 120))
        choose(m, number, "bad name!")
        check("an invalid computer name is refused", m.expect(r"Use letters, digits", 60))
        need("it asks for the name again", m.expect(r"Name for this computer \[xlinos\]: ", 60))
        m.send("testpc\n")
        need("it asks to type the disk name", m.expect(r"Type the device name \(/dev/nvme0n1\)[^\n]*\r?\n> ", 60))
        m.send("/dev/sda\n")
        check("a wrong disk name is refused", m.expect(r"name does not match, nothing was changed", 60))
        need("it offers to start again", m.expect(r"Press Enter to start again", 60))
        check("nothing was written to the disk", disk_untouched())
        m.send("\n")
        need("the disk question comes back", m.expect(r"Disk number [^\n]*: ", 180))
        choose(m, number, "testpc")
        need("it asks to type the disk name again", m.expect(r"Type the device name [^\n]*\r?\n> ", 60))
        m.send("/dev/nvme0n1\n")
        check("the installation starts", m.expect(r"Installing\. This takes several minutes", 600))
        got = m.expect(KEY_RE + r"|installation FAILED|was not prepared", 3600)
        key = got.group(1) if got else None
        need("boot B: the installation ends with a recovery key", key, repr(m.buf[-1500:]))
        secrets_seen["recovery_key"] = key
        need("it asks to confirm the key was saved", m.expect(r"Type SAVED", 60))
        m.send("ok\n")
        check("anything but SAVED asks again", m.expect(r"Type SAVED", 60))
        m.send("saved\n")
        need("boot B: it says XlinOS is installed", m.expect(r"Press Enter to power off", 60))
        m.send("\n")
        check("boot B: the boot menu entry was written",
              re.search(r'boot menu: Boot[0-9A-F]{4} "XlinOS" is now first', m.buf) is not None)
        check("boot B: the computer powers off", m.ended(600))
        return key
    finally:
        m.stop()


def disk_boots(key):
    # recovery needs the accounts, so boot C finishes the first-boot setup and shuts down cleanly
    passwords = {n: secrets.token_urlsafe(14) for n in ("sur_pw", "login_pw", "sus_pw")}
    secrets_seen.update(passwords)
    # same firmware settings as the installation, the stick still plugged in and not forced first: the boot menu
    # entry the installer added must win over it
    m = Machine(with_stick=True, keep_settings=True, stick_first=False)
    try:
        check("boot C: the firmware starts the XlinOS boot menu entry, though the stick is still plugged in",
              m.expect(r'BdsDxe: starting Boot[0-9A-F]{4} "XlinOS"', 300), repr(m.buf[-800:]))
        need("boot C: the installed disk starts the first-boot setup", m.expect(r"FIRST-BOOT SETUP", 900))
        for prompt, answer in ((r"SUR password: ", passwords["sur_pw"]), (r"SUR password again: ", passwords["sur_pw"]),
                               (r"Administrator name: ", "usbadmin"), (r"password: ", passwords["login_pw"]),
                               (r"password again: ", passwords["login_pw"]), (r"password: ", passwords["sus_pw"]),
                               (r"password again: ", passwords["sus_pw"])):
            need("boot C: the setup asks " + prompt.strip(": "), m.expect(prompt, 90))
            m.send(answer + "\n")
        need("boot C: the setup completes", m.expect(r"Setup complete", 180))
        check("boot C: the login prompt carries the chosen computer name", m.expect(r"testpc login: ", 240))
        time.sleep(10)
        m.mon.sendall(b"system_powerdown\n")  # the power button
        check("boot C: the power button shuts the computer down", m.ended(300))
    finally:
        m.stop()
    esp_flag(disk_img, "xlinos.recovery", True)
    m = Machine(with_stick=False)
    try:
        need("boot D: the recovery console of the installed disk appears", m.expect(r"Recovery key: ", 900))
        m.send(key + "\n")
        check("boot D: the recovery key shown by the installer is accepted", m.expect(r"New SUR password: ", 90))
    finally:
        m.stop()


try:
    screen_boot()
    disk_boots(install_boot())
except Exception as err:  # keep the report honest
    fails += 1
    say("FAIL test driver error: %s: %s" % (type(err).__name__, err))
finally:
    log = redact("\n=====\n".join(transcript))
    with open(os.path.join(outdir, "usb-serial.log"), "w", encoding="utf-8") as f:
        f.write(log)
    shutil.rmtree(work, ignore_errors=True)
    if fails:
        print("---- last 60 lines of the redacted serial transcript ----")
        print("\n".join(log.splitlines()[-60:]))
    say("DONE failures=%d" % fails)
    sys.exit(1 if fails else 0)
