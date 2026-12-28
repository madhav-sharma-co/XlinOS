#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
"""Wi-Fi test of the packed XlinOS base, on two simulated radios (mac80211_hwsim) of the HOST's kernel.

The base is unpacked and its own dbus and iwd are run in a chroot: one radio is an access point with a WPA2
password, the other joins it. That tests XlinOS's userspace (iwd, its D-Bus policy), NOT the Xlin kernel, its Intel
driver or a real card. It also checks that every Intel firmware file shipped is one the Xlin driver asks for.
The passwords are random and are only ever written to files inside the test copy.

Usage (root): test-wifi.py ARCHIVE KERNEL_PKG_DIR WORK_DIR
"""
import glob
import os
import re
import secrets
import shutil
import subprocess
import sys
import time

archive, kernel_pkg, work = sys.argv[1], sys.argv[2], os.path.realpath(sys.argv[3])
root = os.path.join(work, "root")
SSID = "XlinTest"
ANSI = re.compile(r"\x1b\[[0-9;?]*[ -/]*[@-~]")
fails = 0


def check(what, ok, detail=""):
    global fails
    if not ok:
        fails += 1
    print("XLINOS-WIFI: %s %s%s" % ("PASS" if ok else "FAIL", what, " :: " + detail if detail and not ok else ""),
          flush=True)
    return ok


def chroot(*cmd, user=None, timeout=60):
    """(exit code, output) of a program of the unpacked system."""
    who = ["--userspec=%s" % user] if user else []  # no runuser: it would need a PAM session
    try:
        r = subprocess.run(["chroot", *who, root, "/usr/bin/env", "-i", "PATH=/usr/bin:/usr/sbin", "TERM=dumb", *cmd],
                           stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return 124, "timed out"
    return r.returncode, ANSI.sub("", r.stdout + r.stderr)


def put(path, text, mode=0o644):
    full = os.path.join(root, path)
    os.makedirs(os.path.dirname(full), exist_ok=True)
    with open(full, "w") as f:
        f.write(text)
    os.chmod(full, mode)


def eventually(test, seconds):
    end = time.time() + seconds
    while True:
        value = test()
        if value or time.time() > end:
            return value
        time.sleep(2)


def firmware_names():
    mods = os.path.join(work, "modules")
    os.makedirs(mods, exist_ok=True)
    tarball = glob.glob(os.path.join(kernel_pkg, "modules-*.tar.zst"))[0]
    subprocess.run(["tar", "--zstd", "-xf", tarball, "-C", mods], check=True)
    driver = glob.glob(os.path.join(mods, "**", "iwlwifi.ko*"), recursive=True)[0]
    out = subprocess.run(["modinfo", "-F", "firmware", driver], check=True, capture_output=True, text=True).stdout
    return set(out.split())


def main():
    os.makedirs(root)
    subprocess.run(["tar", "--zstd", "-xpf", archive, "-C", root], check=True)

    shipped = sorted(os.path.basename(p) for p in glob.glob(os.path.join(root, "usr/lib/firmware/iwlwifi-*")))
    wanted = firmware_names()
    check("the firmware of the Dell Latitude 7390's Intel 8265 is included", "iwlwifi-8265-36.ucode.zst" in shipped,
          repr(shipped))
    check("every shipped Intel firmware file is one the Xlin kernel driver asks for",
          bool(shipped) and all(n.removesuffix(".zst") in wanted for n in shipped), repr(shipped))
    check("the firmware licence and the regulatory database are included", all(
        os.path.isfile(os.path.join(root, p)) for p in (
            "usr/share/doc/iwlwifi-firmware/LICENCE.iwlwifi_firmware", "usr/lib/firmware/regulatory.db",
            "usr/lib/firmware/regulatory.db.p7s")))
    check("iwd is enabled", os.path.islink(os.path.join(root, "etc/systemd/system/multi-user.target.wants/iwd.service")))

    subprocess.run(["modprobe", "mac80211_hwsim", "radios=2"], check=True)
    radios = eventually(lambda: (lambda n: n if len(n) == 2 else None)(sorted(
        os.path.basename(p) for p in glob.glob("/sys/devices/virtual/mac80211_hwsim/hwsim*/net/*"))), 30)
    if not check("two simulated radios exist", radios):
        return
    time.sleep(3)  # let the host's udev finish renaming
    radios = sorted(os.path.basename(p) for p in glob.glob("/sys/devices/virtual/mac80211_hwsim/hwsim*/net/*"))
    station, ap = radios

    mounts = [(["-t", "proc", "proc"], "proc"), (["-t", "sysfs", "sysfs"], "sys"), (["--bind", "/dev"], "dev"),
              (["-t", "tmpfs", "tmpfs"], "run")]
    mounted, running = [], []
    log = open(os.path.join(work, "daemons.log"), "w")
    try:
        for args, where in mounts:
            subprocess.run(["mount", *args, os.path.join(root, where)], check=True)
            mounted.append(os.path.join(root, where))
        os.makedirs(os.path.join(root, "run/dbus"))
        put("etc/machine-id", secrets.token_hex(16) + "\n")
        # keep the host's interface names
        put("etc/iwd/main.conf", "[DriverQuirks]\nDefaultInterface=*\n")
        password = secrets.token_urlsafe(16)
        put(f"var/lib/iwd/ap/{SSID}.ap", f"[Security]\nPassphrase={password}\n", 0o600)
        put(f"var/lib/iwd/{SSID}.psk", f"[Security]\nPassphrase={password}\n", 0o600)
        for name, groups in (("wifiadmin", "xlin-admin"), ("wifiuser", "")):
            code, out = chroot("useradd", "-M", *(("-G", groups) if groups else ()), name)
            check("test account %s is created" % name, code == 0, out)

        for cmd in (["/usr/bin/dbus-daemon", "--system", "--nofork", "--nopidfile"], ["/usr/lib/iwd/iwd"]):
            running.append(subprocess.Popen(["chroot", root, *cmd], stdout=log, stderr=log))
            time.sleep(3)
        check("dbus and iwd are running", all(p.poll() is None for p in running))

        def listed():
            out = chroot("iwctl", "device", "list")[1]
            return station in out and ap in out

        check("iwd sees both radios", eventually(listed, 30), chroot("iwctl", "device", "list")[1])
        code, out = chroot("iwctl", "device", ap, "set-property", "Mode", "ap")
        check("one radio is switched to access point mode", code == 0, out)
        time.sleep(3)
        code, out = chroot("iwctl", "ap", ap, "start-profile", SSID)
        check("the access point starts with a WPA2 password", code == 0, out)

        def seen():
            chroot("iwctl", "station", station, "scan")
            time.sleep(3)
            return SSID in chroot("iwctl", "station", station, "get-networks")[1]

        check("the other radio finds the network", eventually(seen, 60))

        def state():
            out = chroot("iwctl", "station", station, "show")[1]
            m = re.search(r"State\s+(\S+)", out)
            return m.group(1) if m else ""

        code, out = chroot("iwctl", "station", station, "connect", SSID, timeout=90)
        check("it joins with the right password", code == 0 and eventually(lambda: state() == "connected", 30),
              "%s %s state=%s" % (code, out, state()))

        out = chroot("iwctl", "station", station, "show", user="wifiadmin")[1]
        check("an administrator may manage Wi-Fi", "connected" in out, out)
        out = chroot("iwctl", "station", station, "show", user="wifiuser")[1]
        check("an account that is not an administrator may not", "connected" not in out, out)

        chroot("iwctl", "station", station, "disconnect")
        eventually(lambda: state() == "disconnected", 20)
        put(f"var/lib/iwd/{SSID}.psk", f"[Security]\nPassphrase={secrets.token_urlsafe(16)}\n", 0o600)
        time.sleep(3)
        code, out = chroot("iwctl", "station", station, "connect", SSID, timeout=90)
        time.sleep(5)
        check("a wrong password does not join", state() != "connected", "%s %s" % (code, out))
    finally:
        for proc in reversed(running):
            proc.terminate()
            try:
                proc.wait(timeout=15)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()
        for where in reversed(mounted):
            subprocess.run(["umount", where], check=False)
        log.close()
        if fails:
            print("---- daemon log ----")
            with open(os.path.join(work, "daemons.log"), errors="replace") as f:
                print("".join(f.readlines()[-60:]))


try:
    main()
except Exception as err:  # keep the report honest
    check("test driver: %s: %s" % (type(err).__name__, err), False)
finally:
    # free the space, but never while anything is still mounted inside
    with open("/proc/mounts") as f:
        busy = any(line.split()[1].startswith(root + "/") for line in f)
    if not busy:
        shutil.rmtree(root, ignore_errors=True)
    print("XLINOS-WIFI: DONE failures=%d" % fails)
    sys.exit(1 if fails else 0)
