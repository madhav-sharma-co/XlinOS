#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
"""End-to-end test of the first boot of the X3c disk image (QEMU + OVMF + GRUB, serial console).

Boot 1 (fresh disk, no accounts): the first-boot setup must appear, no login prompt may appear before it is
finished, bad input must be refused, then the accounts are created and a real login through agetty, login and PAM
must work (also: root is refused, a wrong password is refused, SUS and SUR logins work for the new administrator).
Boot 2 (same disk): no setup, straight to the login prompt; login works again.
Passwords are random, typed over the serial console with echo off, and removed from every saved log.
Usage: boot-x4c.py DISK_IMAGE RESULT_DIR [RECOVERY_KEY_FILE]
With a recovery key file (installed disks, S6) three more boots test the recovery console: boot 3 refuses a wrong key,
accepts the right one, sets a new SUR password and shows a new key; boot 4 logs in with the new SUR password (the old
one fails); boot 5 refuses the old key. On those disks boot 2 also tests the network: an address by DHCP, a name, a
download over HTTPS with the system's certificates, and the refusal of a server with an untrusted certificate.
"""
import codecs
import http.server
import os
import re
import secrets
import shutil
import socket
import ssl
import subprocess
import sys
import threading
import time

disk, outdir = sys.argv[1], sys.argv[2]
os.makedirs(outdir, exist_ok=True)
work = os.path.join(outdir, "x4c-work")
os.makedirs(work, exist_ok=True)
run_img = os.path.join(work, "disk.img")
sock_path = os.path.join(work, "serial.sock")


def first(paths):
    return next((p for p in paths if os.path.exists(p)), None)


code = first(["/usr/share/OVMF/OVMF_CODE_4M.fd", "/usr/share/OVMF/OVMF_CODE.fd"])
vars_src = first(["/usr/share/OVMF/OVMF_VARS_4M.fd", "/usr/share/OVMF/OVMF_VARS.fd"])
if not code or not vars_src:
    sys.exit("OVMF not installed")
subprocess.run(["cp", "--sparse=always", disk, run_img], check=True)
vars_img = os.path.join(work, "vars.fd")
shutil.copy(vars_src, vars_img)
accel = "kvm" if os.access("/dev/kvm", os.W_OK) else "tcg"
print("QEMU acceleration:", accel, flush=True)

SECRETS = {}
fails = 0
transcript = []


def redact(text):
    for name, value in SECRETS.items():
        text = text.replace(value, "<%s>" % name)
    return text


def say(line):
    print("XLINOS-X4C: " + line, flush=True)


def check(what, ok, detail=""):
    global fails
    if ok:
        say("PASS " + what)
    else:
        fails += 1
        say("FAIL " + what + (" :: " + detail if detail else ""))
    return ok


class Console:
    """The VM's serial console over a unix socket, collected in a background thread."""

    def __init__(self):
        self.buf = ""
        # serial output arrives in arbitrary pieces: a multi-byte symbol (❯ ◆) must not be decoded half by half
        self.decoder = codecs.getincrementaldecoder("utf-8")("replace")
        self.pos = 0
        self.sock = None
        self.lock = threading.Lock()
        deadline = time.time() + 60
        while True:
            try:
                s = socket.socket(socket.AF_UNIX)
                s.connect(sock_path)
                self.sock = s
                break
            except OSError:
                s.close()
                if time.time() > deadline:
                    raise
                time.sleep(0.5)
        threading.Thread(target=self.reader, daemon=True).start()

    def reader(self):
        while True:
            try:
                data = self.sock.recv(4096)
            except OSError:
                return
            if not data:
                return
            with self.lock:
                self.buf += self.decoder.decode(data)

    def send(self, text):
        self.sock.sendall(text.encode())

    def expect(self, pattern, timeout):
        rx = re.compile(pattern)
        end = time.time() + timeout
        while time.time() < end:
            with self.lock:
                m = rx.search(self.buf, self.pos)
                if m:
                    self.pos = m.end()
                    return True
            time.sleep(0.2)
        return False

    def seen(self, pattern):
        with self.lock:
            return re.search(pattern, self.buf) is not None

    def text_since(self, pos):
        with self.lock:
            return self.buf[pos:]

    def close(self):
        transcript.append(self.buf)
        try:
            self.sock.close()
        except OSError:
            pass


def launch():
    if os.path.exists(sock_path):
        os.unlink(sock_path)
    return subprocess.Popen([
        "qemu-system-x86_64", "-machine", "q35,accel=" + accel, "-cpu", "max", "-smp", "2", "-m", "4096",
        "-no-reboot", "-display", "none", "-monitor", "none",
        "-drive", "if=pflash,format=raw,readonly=on,file=" + code,
        "-drive", "if=pflash,format=raw,file=" + vars_img,
        "-drive", "if=none,id=d0,file=%s,format=raw" % run_img, "-device", "virtio-blk-pci,drive=d0",
        "-netdev", "user,id=n0", "-device", "virtio-net-pci,netdev=n0", "-device", "virtio-rng-pci",
        "-device", "qemu-xhci",  # a USB controller, so that lsusb has something to list
        "-serial", "unix:%s,server=on,wait=off" % sock_path,
    ])


counter = [0]


# terminal control sequences: colours and bracketed paste (CSI), and the OSC 3008 context marks that systemd's
# profile.d snippet writes around every command
CONTROL = re.compile(r"\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)|\x1b\[[0-9;?]*[ -/]*[@-~]")


def shell(con, command, timeout=60):
    """Runs COMMAND in the logged-in shell and returns its output (the typed command echo is cut off)."""
    counter[0] += 1
    token = "END%d" % counter[0]
    start = con.pos
    con.send("%s; echo %s_$((1+1))\n" % (command, token))
    ok = con.expect(token + "_2", timeout)
    text = con.text_since(start)
    # cut at the end of the echoed command line, so that neither it nor the prompt before it can satisfy a check
    return CONTROL.sub("", text.split(token + "_2")[0].split("\x1b[?2004l", 1)[-1]) if ok else None


def settle(con, quiet=5, limit=120):
    """Wait until the console has been silent for QUIET seconds. A starting login program drops input that was
    typed before it was ready, so right after a boot the name must not be typed at the first sight of the prompt."""
    end = time.time() + limit
    size, since = len(con.buf), time.time()
    while time.time() < end:
        time.sleep(0.5)
        if len(con.buf) != size:
            size, since = len(con.buf), time.time()
        elif time.time() - since >= quiet:
            return


def login(con, user, password, expect_ok=True):
    if not con.expect(r"login: ", 180):
        return False
    con.send(user + "\n")
    if not con.expect(r"Password: ", 60):
        return False
    con.send(password + "\n")
    if not expect_ok:
        return con.expect(r"Login incorrect", 90)
    return wait_shell(con, 90)


def wait_shell(con, timeout=120):
    """After a login, characters typed before the shell starts are dropped: retry until the shell answers."""
    end = time.time() + timeout
    while time.time() < end:
        con.send("echo READY_$((20+22))\n")
        if con.expect(r"READY_42", 6):
            return True
    return False


def wait_exit(proc, timeout):
    try:
        proc.wait(timeout=timeout)
        return True
    except subprocess.TimeoutExpired:
        proc.kill()
        proc.wait()
        return False


def sur_reboot(con, proc, name, what):
    """SUR login, then end the machine: boot 1 reboots, boot 2 shuts down (QEMU runs with -no-reboot, so either one
    ends the QEMU process)."""
    con.send("xlin sur login\n")
    ok = con.expect(r"SUR password: ", 30)
    con.send(SECRETS["sur_pw"] + "\n")
    check(what + ": SUR login", ok and con.expect(r"\S", 5))
    out = shell(con, "xlin prompt")
    check(what + ": prompt symbol is ! during SUR", out is not None and "!" in out.replace("xlin prompt", ""), repr(out))
    action = "shutdown" if what == "boot 2" else "reboot"
    con.send("xlin system %s\n" % action)
    check(what + ": SUR %s ends the machine" % action, wait_exit(proc, 240))


UNTRUSTED_TEXT = "XLINOS-UNTRUSTED-SERVER"


def untrusted_server():
    """An HTTPS server on this host with a certificate nobody vouches for; the VM reaches it as 10.0.2.2."""
    key, cert = os.path.join(work, "tls.key"), os.path.join(work, "tls.crt")
    subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2", "-subj", "/CN=10.0.2.2",
                    "-addext", "subjectAltName=IP:10.0.2.2", "-keyout", key, "-out", cert], check=True,
                   capture_output=True)

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            body = (UNTRUSTED_TEXT + "\n").encode()
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))  # otherwise curl reports the close as an error
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *args):
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    server.handle_error = lambda *args: None  # the refused handshake is the point of the test
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(cert, key)
    server.socket = context.wrap_socket(server.socket, server_side=True)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


def network_tests(con):
    out = shell(con, "for i in $(seq 30); do ip -4 -o addr show scope global | grep -q ' 10\\.0\\.2\\.' && break; "
                     "sleep 2; done; ip -4 -o addr show scope global", 120)
    check("the network gets an address by DHCP", out is not None and re.search(r"inet 10\.0\.2\.\d+/", out), repr(out))
    out = shell(con, "getent ahostsv4 github.com | head -1", 60)
    check("a name resolves", out is not None and re.search(r"\d+\.\d+\.\d+\.\d+\s+STREAM", out), repr(out))
    out = shell(con, "curl -sS -o /dev/null --retry 5 --retry-delay 5 --retry-all-errors --max-time 60 "
                     "-w 'HTTP=%{http_code} VERSION=%{http_version}\\n' https://github.com/; echo RC_$?", 420)
    check("curl downloads over HTTPS with the system's certificates, using HTTP/2",
          out is not None and "HTTP=200 VERSION=2" in out and "RC_0" in out, repr(out))
    # Wi-Fi: no card in the VM, so only that the service runs and the administrator may talk to it
    out = shell(con, "systemctl is-active iwd; iwctl device list; echo RC_$?", 60)
    check("the Wi-Fi service runs and the administrator can ask it for devices",
          out is not None and "active" in out.split() and "Devices" in out and "RC_0" in out, repr(out))
    server = untrusted_server()
    try:
        url = "https://10.0.2.2:%d/" % server.server_address[1]
        out = shell(con, "curl -sS --max-time 30 %s; echo RC_$?" % url, 90)
        check("a server with an untrusted certificate is refused",
              out is not None and "RC_60" in out and UNTRUSTED_TEXT not in out, repr(out))
        out = shell(con, "curl -sS -k --max-time 30 %s; echo RC_$?" % url, 90)
        check("(that server does answer when the check is switched off by hand)",
              out is not None and UNTRUSTED_TEXT in out and "RC_0" in out, repr(out))
    finally:
        server.shutdown()


def tool_tests(con):
    out = shell(con, "lspci; echo RC_$?", 60)
    check("lspci lists the hardware with names",
          out is not None and "Intel Corporation" in out and "Virtio" in out and "RC_0" in out, repr(out))
    out = shell(con, "lsusb; echo RC_$?", 60)
    check("lsusb lists the USB controller with names",
          out is not None and "Linux Foundation" in out and "RC_0" in out, repr(out))
    out = shell(con, "rm -rf /tmp/g && git init -q /tmp/g && git -C /tmp/g -c user.name=t -c user.email=t@localhost "
                     "commit -q --allow-empty -m first-commit && git -C /tmp/g log --oneline; echo RC_$?", 90)
    check("git makes a repository and a commit", out is not None and "first-commit" in out and "RC_0" in out, repr(out))
    out = shell(con, "git ls-remote https://github.com/madhav-sharma-co/XlinOS HEAD; echo RC_$?", 180)
    check("git reads a repository over HTTPS",
          out is not None and re.search(r"[0-9a-f]{40}\s+HEAD", out) and "RC_0" in out, repr(out))
    out = shell(con, "rm -f /tmp/k /tmp/k.pub && ssh -V && ssh-keygen -q -t ed25519 -N '' -f /tmp/k && "
                     "ssh-keyscan -T 30 -t ed25519 github.com; echo RC_$?; rm -f /tmp/k /tmp/k.pub", 120)
    check("ssh makes a key and talks to a server (github.com's host key)",
          out is not None and "OpenSSH_" in out and "github.com ssh-ed25519 " in out and "RC_0" in out, repr(out))
    out = shell(con, "xpm --version; xpm -Q; echo; xpm -S anything; echo RC_$?", 60)
    check("xpm runs, and refuses to install for an ordinary user",
          out is not None and "libxlinpm" in out and "unless you are root" in out and "RC_1" in out, repr(out))
    out = shell(con, "fakeroot -- id -u; echo RC_$?", 60)
    check("fakeroot works on the Xlin kernel", out is not None and "0" in out.split() and "RC_0" in out, repr(out))


def file_tests(con):
    """`xlin file`: refused without a SUR session, works with one, never touches the account files."""
    out = shell(con, "stat -c %u:%a:%n / /etc /usr /usr/bin /usr/lib /var /boot", 60)
    lines = [l for l in (out or "").split() if ":/" in l]
    check("system directories belong to root and only root can change them",
          len(lines) == 7 and all(l.startswith(("0:755:", "0:555:")) for l in lines), repr(out))
    out = shell(con, "find / -xdev \\( -type f -o -type d \\) -perm -0002 ! -perm -1000 2>/dev/null | head -5; "
                     "echo COUNT_$(find / -xdev \\( -type f -o -type d \\) -perm -0002 ! -perm -1000 2>/dev/null | wc -l)", 180)
    check("no file or directory on the installed system is writable by everyone",
          out is not None and "COUNT_0" in out, repr(out))
    f = "/etc/xlin-edit-test.conf"
    out = shell(con, "xlin file replace %s /etc/hostname; echo RC_$?" % f, 60)
    check("without SUR a system file cannot be written", out is not None and "RC_3" in out and "SUR" in out, repr(out))
    out = shell(con, "xpm update; echo RC_$?", 60)
    check("without a session xpm changes nothing", out is not None and "RC_3" in out and "SUS" in out, repr(out))
    # package changes are on the SUS side. The disk carries a throwaway test repository (add-test-repo.sh).
    con.send("xlin sus login\n")
    ok = con.expect(r"SUS password: ", 30)
    con.send(SECRETS["sus_pw"] + "\n")
    out = shell(con, "xpm update; echo RC_$?", 90)
    check("with SUS, xpm reads the signed test repository as root through the helper",
          ok and out is not None and "xlintest" in out and "RC_0" in out, repr(out))
    out = shell(con, "xpm search hello; echo RC_$?", 60)
    check("an ordinary user can search the repository",
          out is not None and "xlintest/xpm-hello" in out and "RC_0" in out, repr(out))
    out = shell(con, "xpm install xpm-hello --yes; echo RC_$?; cat /usr/share/xpm-hello/marker; xpm list", 120)
    check("with SUS, a signed package installs on the installed system",
          out is not None and "RC_0" in out and "hello from a signed package" in out and "xpm-hello 1.0-1" in out, repr(out))
    out = shell(con, "xpm install no-such-package --yes; echo RC_$?", 60)
    check("xpm install says when there is no such package",
          out is not None and "target not found" in out and "RC_1" in out, repr(out))
    out = shell(con, "xpm upgrade --yes; echo RC_$?", 90)
    check("xpm upgrade finds nothing newer", out is not None and "Nothing to do" in out and "RC_0" in out, repr(out))
    out = shell(con, "xpm remove xpm-hello --yes; echo RC_$?; test ! -e /usr/share/xpm-hello/marker && echo GONE_$((40+2))", 120)
    check("with SUS, the package is removed again",
          out is not None and "RC_0" in out and "GONE_42" in out, repr(out))
    out = shell(con, "xlin file replace %s /etc/hostname; echo RC_$?; xlin sus logout" % f, 60)
    check("SUS still cannot write a system file", out is not None and "RC_3" in out and "SUR" in out, repr(out))
    con.send("xlin sur login\n")
    ok = con.expect(r"SUR password: ", 30)
    con.send(SECRETS["sur_pw"] + "\n")
    out = shell(con, "xlin sur status")
    check("SUR login for the file commands", ok and out is not None and "SUR session: active" in out, repr(out))
    out = shell(con, "echo one-line > /tmp/src && xlin file replace %s /tmp/src && cat %s; echo RC_$?" % (f, f), 90)
    check("SUR creates a system file", out is not None and "Created" in out and "RC_0" in out
          and "one-line" in out.split("Created")[-1], repr(out))
    out = shell(con, "EDITOR='sed -i s/one/two/' xlin file edit %s && cat %s; stat -c %%U:%%a %s" % (f, f, f), 90)
    check("SUR edits it with an editor run as the user; owner and permissions stay",
          out is not None and "previous version" in out and "two-line" in out and "root:644" in out, repr(out))
    out = shell(con, "EDITOR=true xlin file edit %s; echo RC_$?" % f, 60)
    check("an unchanged edit writes nothing", out is not None and "No changes" in out and "RC_0" in out, repr(out))
    out = shell(con, "EDITOR=true xlin file edit /etc/shadow; echo RC_$?", 60)
    check("the account files are refused even to SUR", out is not None and "protected" in out and "RC_1" in out, repr(out))
    # the default editor, on the screen: nano writes with Ctrl+O, Enter and leaves with Ctrl+X
    con.send("clear; xlin file edit %s\n" % f)
    ok = con.expect(r"Read 1 line", 60)  # nano has the file open
    time.sleep(3)
    con.send("typed-in-nano ")
    time.sleep(2)
    con.send("\x0f")
    time.sleep(2)
    con.send("\r")
    time.sleep(2)
    con.send("\x18")
    time.sleep(3)
    out = shell(con, "cat %s; xlin sur logout" % f, 60)
    check("the default editor is nano and its changes are saved",
          ok and out is not None and "typed-in-nano two-line" in out.split("Saved /etc/")[-1], repr(out))


def su_accepts(con, name, password):
    """Whether su to the ordinary account NAME succeeds with PASSWORD."""
    con.send("su %s -c 'echo SU_$((40+2))'; echo TRY_$((1+1))\n" % name)
    if not con.expect(r"Password: ", 30):
        return False
    start = con.pos
    con.send(password + "\n")
    ok = con.expect(r"TRY_2", 90) and "SU_42" in con.text_since(start)
    time.sleep(1)
    return ok


def security_tests(con, name, login_pw):
    """What an ordinary sign-in must not be able to do."""
    for account in ("sur", "sus-" + name):
        out = shell(con, "su %s -c true; echo RC_$?" % account, 30)
        check("su refuses the credential account %s without asking for a password" % account.split("-")[0],
              out is not None and "Password" not in out and "RC_1" in out, repr(out))
    check("su still works for an ordinary account", su_accepts(con, name, login_pw))
    out = shell(con, "stat -c MODE_%a \"$HOME\"", 30)
    check("the home folder is private", out is not None and "MODE_700" in out, repr(out))
    out = shell(con, "dmesg >/dev/null 2>&1; echo RC_$?", 30)
    check("an ordinary user cannot read the kernel log", out is not None and "RC_1" in out, repr(out))
    out = shell(con, "ss -H -tuln | awk '{print $1, $5}'", 30)
    say("listening sockets: %r" % out)
    check("nothing answers LLMNR or multicast DNS",
          out is not None and ":5355" not in out and ":5353" not in out, repr(out))
    out = shell(con, "systemctl list-units --type=service --state=running --no-legend --plain | awk '{print $1}'", 60)
    say("running services: %r" % out)
    # last, because it locks the account: 4 wrong tries are forgiven, the 5th locks it
    wrong = [su_accepts(con, name, "not-the-password") for _ in range(4)]
    check("four wrong passwords do not lock an ordinary account", not any(wrong) and su_accepts(con, name, login_pw))
    wrong = [su_accepts(con, name, "not-the-password") for _ in range(5)]
    check("five wrong passwords lock it, even against the right one",
          not any(wrong) and not su_accepts(con, name, login_pw))


def main():
    name = "xa" + secrets.token_hex(3)
    SECRETS.update({
        "sur_pw": secrets.token_urlsafe(14), "login_pw": secrets.token_urlsafe(14), "sus_pw": secrets.token_urlsafe(14),
        "wrong_pw": secrets.token_urlsafe(14), "short_pw": "Sh0rt",
    })
    sur_pw, login_pw, sus_pw = SECRETS["sur_pw"], SECRETS["login_pw"], SECRETS["sus_pw"]

    # ---- boot 1: fresh disk, no accounts
    proc = launch()
    con = Console()
    check("boot 1: the first-boot setup appears", con.expect(r"FIRST-BOOT SETUP", 900))
    check("boot 1: it asks for the SUR password", con.expect(r"SUR password: ", 60))
    time.sleep(20)
    check("boot 1: no login prompt is shown before the setup is finished", not con.seen(r"xlinos login: "))
    con.send(SECRETS["short_pw"] + "\n")
    check("a short password is refused", con.expect(r"at least 8 characters", 30))
    check("it asks for the SUR password again", con.expect(r"SUR password: ", 30))
    con.send(sur_pw + "\n"); con.expect(r"SUR password again: ", 30)
    con.send(sur_pw + "x\n")
    check("two different entries are refused", con.expect(r"do not match", 30))
    con.expect(r"SUR password: ", 30); con.send(sur_pw + "\n"); con.expect(r"SUR password again: ", 30); con.send(sur_pw + "\n")
    con.expect(r"Administrator name: ", 30)
    for bad, pat, what in (("sur", r"not allowed", "the name sur"), ("Bad Name", r"use 1 to 31", "an invalid name"),
                           ("sus-" + name, r"not allowed", "a sus- name"), ("root", r"not allowed", "the name root")):
        con.send(bad + "\n")
        check(what + " is refused", con.expect(pat, 30))
        con.expect(r"Administrator name: ", 30)
    con.send(name + "\n")
    con.expect(r"password: ", 30)
    con.send(sur_pw + "\n")
    check("the login password must differ from the SUR password", con.expect(r"must be different", 30))
    con.expect(r"password: ", 30); con.send(login_pw + "\n"); con.expect(r"password again: ", 30); con.send(login_pw + "\n")
    con.expect(r"password: ", 30)
    con.send(login_pw + "\n")
    check("the SUS password must differ from the login password", con.expect(r"must be different", 30))
    con.expect(r"password: ", 30); con.send(sus_pw + "\n"); con.expect(r"password again: ", 30); con.send(sus_pw + "\n")
    check("the setup completes", con.expect(r"Setup complete", 120))
    check("boot 1: the login prompt appears after the setup", con.expect(r"xlinos login: ", 180))
    settle(con)
    con.send("root\n")
    check("root cannot log in", con.expect(r"Password: ", 30) and (con.send(sus_pw + "\n") or True) and con.expect(r"Login incorrect", 90))
    con.expect(r"login: ", 60); con.send(name + "\n"); con.expect(r"Password: ", 30); con.send(SECRETS["wrong_pw"] + "\n")
    check("a wrong password is refused", con.expect(r"Login incorrect", 90))
    con.expect(r"login: ", 60); con.send(name + "\n"); con.expect(r"Password: ", 30); con.send(login_pw + "\n")
    check("the administrator can log in on the serial console", wait_shell(con))
    out = shell(con, "id -nG")
    check("the administrator is in xlin-admin", out is not None and "xlin-admin" in out.replace("id -nG", ""), repr(out))
    out = shell(con, "id -u")
    uids = [l.strip() for l in (out or "").replace("id -u", "").splitlines() if l.strip().isdigit()]
    check("the administrator is a regular account, not root", bool(uids) and int(uids[-1]) >= 1000, repr(out))
    out = shell(con, "getent passwd sur sus-%s | cut -d: -f1,7" % name)
    check("sur and sus-NAME exist with no login shell", out is not None and "sur:/usr/bin/false" in out and ("sus-%s:/usr/bin/false" % name) in out, repr(out))
    out = shell(con, "test -e /var/lib/xlinos/firstboot-done && echo MARKED")
    check("the first-boot marker exists", out is not None and "MARKED" in out.replace("echo MARKED", ""), repr(out))
    con.send("xlin sus login\n")
    ok = con.expect(r"SUS password: ", 30)
    con.send(sus_pw + "\n")
    out = shell(con, "xlin prompt")
    check("SUS login works for the new administrator (prompt ◆)", ok and out is not None and "◆" in out, repr(out))
    sur_reboot(con, proc, name, "boot 1")
    con.close()

    # ---- boot 2: same disk
    proc = launch()
    con = Console()
    check("boot 2: the login prompt appears", con.expect(r"xlinos login: ", 900))
    check("boot 2: the first-boot setup does not run again", not con.seen(r"FIRST-BOOT SETUP"))
    settle(con)
    con.send(name + "\n")
    ok = con.expect(r"Password: ", 30)
    con.send(login_pw + "\n")
    check("boot 2: the administrator can log in", ok and wait_shell(con))
    out = shell(con, "xlin prompt")
    check("boot 2: prompt symbol is ❯ for a normal session", out is not None and "❯" in out, repr(out))
    check("boot 2: the shell shows the XlinOS prompt", con.seen(r"\w+@xlinos ~ ❯ "))
    if len(sys.argv) > 3:  # an installed disk; the X3c test image has no curl
        network_tests(con)
        tool_tests(con)
        file_tests(con)
        security_tests(con, name, login_pw)
    sur_reboot(con, proc, name, "boot 2")
    con.close()
    if len(sys.argv) > 3:
        recovery_tests(name, login_pw, sur_pw)


def esp_flag(on):
    """The test boots the recovery entry by a flag file on the EFI system partition (grub.cfg looks for it)."""
    target = run_img + "@@1048576"
    if on:
        open(os.path.join(work, "flag"), "w").close()
        subprocess.run(["mcopy", "-o", "-i", target, os.path.join(work, "flag"), "::/xlinos.recovery"], check=True)
    else:
        subprocess.run(["mdel", "-i", target, "::/xlinos.recovery"], check=True)


KEY_RE = r"\n    ([0-9A-Z]{5}(?:-[0-9A-Z]{5}){4}-[0-9A-Z])\r?\n"


def recovery_tests(name, login_pw, old_sur_pw):
    old_key = open(sys.argv[3]).read().strip()
    SECRETS["old_recovery_key"] = old_key
    SECRETS["old_recovery_key_plain"] = old_key.replace("-", "")
    new_sur = secrets.token_urlsafe(14)
    SECRETS["new_sur_pw"] = new_sur
    check("the recovery key from the installer has the expected form",
          re.fullmatch(r"[0-9A-Z]{5}(-[0-9A-Z]{5}){4}-[0-9A-Z]", old_key) is not None)

    # ---- boot 3: recovery console
    esp_flag(True)
    proc = launch()
    con = Console()
    check("boot 3: the recovery console appears", con.expect(r"XlinOS RECOVERY", 900))
    check("boot 3: it asks for the recovery key", con.expect(r"Recovery key: ", 60))
    time.sleep(15)
    check("boot 3: no login prompt and no shell are offered", not con.seen(r"xlinos login: "))
    wrong = "".join(secrets.choice("0123456789ABCDEFGHJKMNPQRSTVWXYZ") for _ in range(26))
    SECRETS["wrong_key"] = wrong
    con.send(wrong + "\n")
    check("a wrong recovery key is refused", con.expect(r"not the recovery key", 60))
    con.expect(r"Recovery key: ", 30)
    con.send("tooshort\n")
    check("a malformed key is refused", con.expect(r"not the recovery key", 60))
    con.expect(r"Recovery key: ", 30)
    con.send(old_key.lower() + "\n")
    check("the right key is accepted (case does not matter)", con.expect(r"New SUR password: ", 60))
    con.send("Sh0rt\n")
    check("a short new SUR password is refused", con.expect(r"at least 8 characters", 30))
    con.expect(r"New SUR password: ", 30); con.send(new_sur + "\n"); con.expect(r"again: ", 30); con.send(new_sur + "x\n")
    check("two different entries are refused", con.expect(r"do not match", 30))
    con.expect(r"New SUR password: ", 30); con.send(new_sur + "\n"); con.expect(r"again: ", 30); con.send(new_sur + "\n")
    got = con.expect(KEY_RE, 60)
    new_key = None
    if got:
        m = re.findall(KEY_RE, con.buf)
        new_key = m[-1] if m else None
    check("a NEW recovery key is shown after the reset", bool(new_key) and new_key != old_key, repr(new_key))
    if new_key:
        SECRETS["new_recovery_key"] = new_key
        SECRETS["new_recovery_key_plain"] = new_key.replace("-", "")
    con.expect(r"Press Enter", 30)
    con.send("\n")
    check("boot 3: it restarts the machine when done", con.expect(r"Restarting", 30) and wait_exit(proc, 240))
    con.close()

    # ---- boot 4: normal boot, new SUR password
    esp_flag(False)
    proc = launch()
    con = Console()
    check("boot 4: the login prompt appears", con.expect(r"xlinos login: ", 900))
    settle(con)
    con.send(name + "\n"); ok = con.expect(r"Password: ", 30); con.send(login_pw + "\n")
    check("boot 4: the administrator can log in", ok and wait_shell(con))
    con.send("xlin sur login\n"); con.expect(r"SUR password: ", 30); con.send(old_sur_pw + "\n")
    out = shell(con, "echo RC_$?")
    check("the OLD SUR password no longer works (exit 3)", out is not None and "RC_3" in out, repr(out))
    con.send("xlin sur login\n"); con.expect(r"SUR password: ", 30); con.send(new_sur + "\n")
    out = shell(con, "xlin prompt")
    check("the NEW SUR password works (prompt !)", out is not None and "!" in out.replace("xlin prompt", ""), repr(out))
    out = shell(con, "cat /var/lib/xlinos/recovery.log")
    leaked = sorted(n for n, v in SECRETS.items() if out and v in out)
    keyish = re.search(r"[0-9A-Z]{5}(-[0-9A-Z]{5}){2}", out or "")
    check("the recovery log records the reset and holds no password or key",
          out is not None and "new key stored" in out and not leaked and not keyish,
          "leaked: %s, key-like text: %s, log read: %s" % (leaked, bool(keyish), out is not None))
    con.send("xlin system reboot\n")
    check("boot 4: SUR reboot ends the machine", wait_exit(proc, 240))
    con.close()

    # ---- boot 5: the old key must be dead
    esp_flag(True)
    proc = launch()
    con = Console()
    check("boot 5: the recovery console appears", con.expect(r"Recovery key: ", 900))
    con.send(old_key + "\n")
    check("the OLD recovery key is refused after a recovery", con.expect(r"not the recovery key", 60))
    proc.kill(); proc.wait()
    con.close()


try:
    main()
except Exception as err:  # keep the report honest
    fails += 1
    say("FAIL test driver error: %s: %s" % (type(err).__name__, err))
finally:
    log = redact("\n=====\n".join(transcript))
    with open(os.path.join(outdir, "firstboot-serial.log"), "w", encoding="utf-8") as f:
        f.write(log)
    for p in (run_img,):
        try:
            os.unlink(p)
        except OSError:
            pass
    if fails:
        print("---- last 60 lines of the redacted console transcript ----")
        print("\n".join(log.splitlines()[-60:]))
    say("DONE failures=%d" % fails)
    sys.exit(1 if fails else 0)
