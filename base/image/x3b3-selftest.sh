#!/bin/bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs inside the booted X3b-3 image (as a systemd service) and reports on the serial console.
# Lines start with "XLINOS-X3B3:" so the CI can find them. Powers the machine off at the end.
export PATH=/usr/bin:/usr/sbin
fail=0
say() { echo "XLINOS-X3B3: $*"; }
ok()  { say "PASS $*"; }
bad() { say "FAIL $*"; fail=$((fail + 1)); }
chk() { local what=$1 out; shift; if out=$("$@" 2>&1); then ok "$what"; else bad "$what"; printf '%s\n' "$out" | tail -n 5 | sed 's/^/XLINOS-X3B3:     | /'; fi; }

say "START"
kr=$(uname -r)
[ "$kr" = "6.18.64-xlin" ] && ok "kernel $kr" || bad "kernel is '$kr', expected 6.18.64-xlin"
[ "$(cat /proc/1/comm)" = systemd ] && ok "PID 1 is systemd" || bad "PID 1 is $(cat /proc/1/comm)"
chk "systemd 261" sh -c 'systemctl --version | head -n1 | grep -q 261'
[ "$(findmnt -n -o FSTYPE /)" = ext4 ] && ok "root file system is ext4" || bad "root file system $(findmnt -n -o FSTYPE /)"
ldd --version | head -n1 | grep -q 2.44 && ok "glibc 2.44 (ldd)" || bad "glibc version"
grep -q xlinos.selftest /proc/cmdline && ok "booted with the self-test option" || bad "no self-test option"

state=$(systemctl is-system-running --wait 2>&1 || true)
say "system state: $state"
if [ "$state" = running ]; then ok "systemctl is-system-running = running"; else
  bad "systemctl is-system-running = $state"
  systemctl --failed --no-legend --no-pager 2>&1 | sed 's/^/XLINOS-X3B3:     failed unit: /'
fi

id=$(cat /etc/machine-id); [ "${#id}" = 32 ] && ok "machine id created at first boot" || bad "machine id '${id:0:8}'"
chk "journal has entries for this boot" sh -c '[ "$(journalctl -b --no-pager | wc -l)" -gt 20 ]'
chk "udev knows the root disk" sh -c 'udevadm info /dev/vda | grep -q "^E: DEVNAME=/dev/vda"'
chk "kernel modules are installed (modules.dep)" test -f /usr/lib/modules/6.18.64-xlin/modules.dep

# network (QEMU user-mode network: DHCP gives 10.0.2.x)
for i in $(seq 1 30); do ip -4 addr show 2>/dev/null | grep -q 'inet 10\.0\.2\.' && break; sleep 1; done
chk "DHCP address on the virtual NIC (systemd-networkd)" sh -c 'ip -4 addr show | grep -q "inet 10\.0\.2\."'
chk "name resolution is configured (systemd-resolved)" sh -c 'test -L /etc/resolv.conf && grep -q nameserver /etc/resolv.conf'

# U8: glibc 2.44 on kernel 6.18 (built with --enable-kernel=5.10)
mkdir -p /tmp/u8 && cd /tmp/u8
if gcc -O2 -pthread -o u8 /usr/lib/xlinos/u8-glibc-kernel-test.c 2>gcc.log; then
  ./u8 > u8.out 2>&1; rc=$?
  sed 's/^/XLINOS-X3B3: /' u8.out
  [ "$rc" = 0 ] && grep -q 'U8 DONE failures=0' u8.out && ok "U8 kernel interface test" || bad "U8 kernel interface test (exit $rc)"
else
  bad "could not compile the U8 test"; sed 's/^/XLINOS-X3B3:     | /' gcc.log | tail -n 5
fi
chk "python3 ssl/sqlite3/bz2/lzma/ctypes" python3 -c 'import ssl,sqlite3,bz2,lzma,ctypes,hashlib'
chk "perl runs" perl -e 'print "ok\n"'
chk "a service can be started and stopped" sh -c 'systemd-run --wait --collect -p Type=oneshot /usr/bin/true'
chk "locale C.UTF-8 and getent" sh -c 'locale -a | grep -qi "^c.utf-\?8$" && getent hosts localhost'

# Booted from a disk through UEFI firmware and GRUB (the X3c image): root is selected by PARTUUID.
if grep -q 'root=PARTUUID=' /proc/cmdline; then
  [ -d /sys/firmware/efi ] && ok "booted through UEFI firmware (/sys/firmware/efi)" || bad "no /sys/firmware/efi"
  [ "$(findmnt -n -o SOURCE / | sed 's/[0-9]*$//')" = /dev/vda ] && ok "root is on a partition of the disk ($(findmnt -n -o SOURCE /))" || bad "root source $(findmnt -n -o SOURCE /)"
  [ "$(findmnt -n -o FSTYPE /boot/efi)" = vfat ] && ok "EFI system partition mounted at /boot/efi (vfat)" || bad "/boot/efi is not a mounted vfat partition"
  chk "GRUB EFI binary on the EFI system partition" test -s /boot/efi/EFI/BOOT/BOOTX64.EFI
  chk "partition table is GPT" sh -c 'lsblk -no PTTYPE /dev/vda | head -n1 | grep -qx gpt'
  chk "kernel and config are in /boot of the root file system" sh -c 'test -s /boot/vmlinuz-xlin-6.18.64-xlin && test -s /boot/config-6.18.64-xlin'
fi

# X4a: Linux-PAM and shadow with PAM. Only in images built from the X4a result.
if grep -q '^x4a=complete' /.xlinos-x3b/BUILD-INFO 2>/dev/null; then
  chk "login is linked with libpam" sh -c 'ldd /usr/bin/login | grep -q libpam.so'
  chk "passwd is linked with libpam" sh -c 'ldd /usr/bin/passwd | grep -q libpam.so'
  chk "pam_unix.so is installed" test -s /usr/lib/security/pam_unix.so
  chk "PAM files for login, passwd, su and others" sh -c 'for f in login passwd su chpasswd useradd other system-auth; do test -s /etc/pam.d/$f || exit 1; done'
  chk "no PAM file allows empty passwords (no nullok)" sh -c '! cat /etc/pam.d/* | grep -v "^[[:space:]]*#" | grep -q nullok'
  chk "systemd itself is intact after the PAM install" test -x /usr/lib/systemd/systemd
  cat > /tmp/pamcheck.py <<'PYEOF'
import ctypes, os, sys
pam = ctypes.CDLL("libpam.so.0"); libc = ctypes.CDLL("libc.so.6")
class Msg(ctypes.Structure): _fields_ = [("style", ctypes.c_int), ("msg", ctypes.c_char_p)]
class Resp(ctypes.Structure): _fields_ = [("resp", ctypes.c_void_p), ("retcode", ctypes.c_int)]
CONV = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_int, ctypes.POINTER(ctypes.POINTER(Msg)), ctypes.POINTER(ctypes.POINTER(Resp)), ctypes.c_void_p)
class Conv(ctypes.Structure): _fields_ = [("conv", CONV), ("data", ctypes.c_void_p)]
libc.calloc.restype = ctypes.c_void_p; libc.strdup.restype = ctypes.c_void_p
pw = os.environ.get("XLIN_PW", "").encode()
def cb(n, msgs, resp, data):
    arr = libc.calloc(n, ctypes.sizeof(Resp)); resp[0] = ctypes.cast(arr, ctypes.POINTER(Resp))
    for i in range(n):
        if msgs[i].contents.style in (1, 2): resp[0][i].resp = libc.strdup(pw)
    return 0
c = Conv(CONV(cb), None); h = ctypes.c_void_p()
pam.pam_start.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.POINTER(Conv), ctypes.POINTER(ctypes.c_void_p)]
pam.pam_authenticate.argtypes = [ctypes.c_void_p, ctypes.c_int]; pam.pam_acct_mgmt.argtypes = [ctypes.c_void_p, ctypes.c_int]
pam.pam_end.argtypes = [ctypes.c_void_p, ctypes.c_int]
rc = pam.pam_start(sys.argv[1].encode(), sys.argv[2].encode(), ctypes.byref(c), ctypes.byref(h))
if rc != 0: print("pam_start failed", rc); sys.exit(2)
rc = pam.pam_authenticate(h, 0)
if rc == 0: rc = pam.pam_acct_mgmt(h, 0)
pam.pam_end(h, rc)
sys.exit(0 if rc == 0 else 1)
PYEOF
  authok()  { XLIN_PW="$3" python3 /tmp/pamcheck.py "$1" "$2"; }
  pw=$(python3 -c 'import secrets;print(secrets.token_urlsafe(24))')
  if useradd -m -s /bin/bash xlintest 2>/dev/null; then
    printf 'xlintest:%s\n' "$pw" | chpasswd && ok "set a throwaway password through chpasswd (standard input)" || bad "chpasswd failed"
    authok login xlintest "$pw" && ok "PAM login accepts the right password" || bad "PAM login refused the right password"
    authok login xlintest "wrong-$pw" && bad "PAM login ACCEPTED a wrong password" || ok "PAM login refuses a wrong password"
    authok login xlintest "" && bad "PAM login ACCEPTED an empty password" || ok "PAM login refuses an empty password"
    authok no-such-pam-service xlintest "$pw" && bad "a service without a PAM file was ACCEPTED" || ok "a service without a PAM file is refused (other)"
    passwd -d xlintest >/dev/null 2>&1
    authok login xlintest "" && bad "an account with an empty password could log in" || ok "an account with an empty password cannot log in"
    printf 'xlintest:%s\n' "$pw" | chpasswd; passwd -l xlintest >/dev/null 2>&1
    authok login xlintest "$pw" && bad "a locked account could log in" || ok "a locked account cannot log in"
    userdel -r xlintest >/dev/null 2>&1; id xlintest >/dev/null 2>&1 && bad "test account not removed" || ok "throwaway account removed"
  else
    bad "could not create the throwaway account"
  fi
  authok login root "$pw" && bad "root could log in" || ok "root cannot log in with a password (account locked)"
  unset pw; rm -f /tmp/pamcheck.py
fi

f=$(awk -F: '$1=="root"{print $2}' /etc/shadow)
case "$f" in '!'*|'*'*) ok "root account is locked" ;; *) bad "root account is not locked" ;; esac

say "DONE failures=$fail"
sync
systemctl poweroff
