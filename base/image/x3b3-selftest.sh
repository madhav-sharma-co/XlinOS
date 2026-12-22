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

# X4b: the Xlin CLI and the SUS/SUR helper in the base. Only in images built with them.
if [ -x /usr/lib/xlin/xlin-privd ]; then
  chk "xlin runs and prints its version" sh -c 'xlin --version | grep -q "^xlin "'
  chk "xlin and xlin-privd have no missing libraries" sh -c '! ldd /usr/bin/xlin /usr/lib/xlin/xlin-privd | grep -q "not found"'
  chk "xlin-admin group exists and no sur or sus-* account exists yet in the base" sh -c 'getent group xlin-admin >/dev/null && ! getent passwd sur >/dev/null'
  chk "xlin-privd socket is listening" sh -c 'systemctl is-active --quiet xlin-privd.socket'
  chk "pam_faillock is installed" test -s /usr/lib/security/pam_faillock.so
  cat > /tmp/as.py <<'PYEOF'
import os, pwd, sys
u = pwd.getpwnam(sys.argv[1]); os.initgroups(u.pw_name, u.pw_gid); os.setgid(u.pw_gid); os.setuid(u.pw_uid)
env = {"PATH": "/usr/bin:/usr/sbin", "LANG": "C.UTF-8", "HOME": u.pw_dir, "USER": u.pw_name}
os.execvpe(sys.argv[2], sys.argv[2:], env)
PYEOF
  as() { local u=$1; shift; python3 /tmp/as.py "$u" "$@"; }
  login() { local u=$1 level=$2 pw=$3; printf '%s\n' "$pw" | as "$u" xlin "$level" login --password-stdin; }
  export -f as login
  expect() { local name=$1 want=$2; out=$(timeout 60 bash -c "$3" </dev/null 2>&1); local rc=$?
    if [ "$rc" -eq "$want" ]; then ok "$name"; else bad "$name (exit $rc, wanted $want): $out"; fi; }
  journal_has() { local i; for i in 1 2 3 4 5 6; do journalctl -b --no-pager 2>/dev/null | grep -q -- "$1" && return 0; sleep 1; done; return 1; }
  mkadmin() { useradd -m -s /bin/bash "$1" && usermod -aG xlin-admin "$1" && useradd -r -M -s /usr/bin/nologin "sus-$1" && printf 'sus-%s:%s\n' "$1" "$sus_pw-$1" | chpasswd; }
  # Throwaway random passwords, never printed and never on a command line.
  sus_pw=$(python3 -c 'import secrets;print(secrets.token_urlsafe(12))'); sur_pw=$(python3 -c 'import secrets;print(secrets.token_urlsafe(12))')
  export sus_pw sur_pw
  useradd -m -s /bin/bash tuser
  mkadmin tadmin; mkadmin tadmin2
  useradd -r -M -s /usr/bin/nologin sur; printf 'sur:%s\n' "$sur_pw" | chpasswd
  tuid=$(id -u tuser)

  expect "prompt of a normal user works" 0 'as tadmin xlin prompt'
  [ "$out" = "❯" ] && ok "prompt symbol is ❯" || bad "prompt symbol is '$out'"
  expect "no SUS session: a privileged command is denied (exit 3)" 3 'as tadmin xlin service restart systemd-resolved'
  expect "wrong SUS password is denied (exit 3)" 3 'login tadmin sus wrong-password'
  journal_has 'user=tadmin level=sus result=denied' && ok "failed login is in the journal" || bad "failed login missing from the journal"
  expect "non-member of xlin-admin cannot log in even with a right password (exit 3)" 3 'login tuser sus "$sus_pw-tadmin"'
  expect "the SUR password does not open SUS (exit 3)" 3 'login tadmin2 sus "$sur_pw"'
  expect "right SUS password starts a session" 0 'login tadmin sus "$sus_pw-tadmin"'
  expect "prompt during SUS works" 0 'as tadmin xlin prompt'
  [ "$out" = "◆" ] && ok "prompt symbol is ◆ during a SUS session" || bad "prompt symbol is '$out' during SUS"
  expect "SUS can restart a service" 0 'as tadmin xlin service restart systemd-resolved'
  expect "SUS can create an account" 0 'as tadmin xlin user create ttemp'
  chk "the created account exists" id ttemp
  expect "SUS can read the log" 0 'as tadmin xlin log show systemd-resolved'
  expect "SUS cannot do a SUR operation (exit 3)" 3 'as tadmin xlin user delete ttemp'
  expect "SUS cannot touch a system account (exit 1)" 1 'as tadmin xlin user lock daemon'
  expect "the CLI refuses an account named sur (exit 2, usage error)" 2 'as tadmin xlin user create sur'
  expect "the SUS password does not open SUR (exit 3)" 3 'login tadmin sur "$sus_pw-tadmin"'
  expect "right SUR password starts a session" 0 'login tadmin sur "$sur_pw"'
  expect "prompt during SUR works" 0 'as tadmin xlin prompt'
  [ "$out" = "!" ] && ok "prompt symbol is ! during a SUR session" || bad "prompt symbol is '$out' during SUR"
  expect "SUR can delete an account" 0 'as tadmin xlin user delete ttemp'
  id ttemp >/dev/null 2>&1 && bad "the deleted account still exists" || ok "the deleted account is gone"
  # The sur account can never be deleted or changed, not even by SUR; credential accounts are not touched directly.
  # The CLI already rejects these names as invalid (exit 2); the helper refuses them as well (unit-tested in xlin-privd).
  expect "sur cannot be deleted, not even in a SUR session (exit 2)" 2 'as tadmin xlin user delete sur'
  expect "sur cannot be locked (exit 2)" 2 'as tadmin xlin user lock sur'
  expect "a sus-NAME credential account cannot be deleted directly (exit 2)" 2 'as tadmin xlin user delete sus-tadmin'
  getent passwd sur >/dev/null && getent passwd sus-tadmin >/dev/null && ok "sur and sus-tadmin still exist" || bad "a protected account disappeared"
  # An administrator can be deleted; the SUS credential account goes with the administrator.
  mkadmin tcasc
  expect "SUR can delete an administrator (exit 0)" 0 'as tadmin xlin user delete tcasc'
  getent passwd tcasc >/dev/null || getent passwd sus-tcasc >/dev/null && bad "the deleted administrator or its credential account is still there" || ok "administrator and its sus-NAME account are both gone"
  # The last administrator cannot be deleted.
  expect "SUR can delete one of two administrators (exit 0)" 0 'as tadmin xlin user delete tadmin2'
  expect "the last administrator cannot be deleted (exit 1)" 1 'as tadmin xlin user delete tadmin'
  getent passwd tadmin >/dev/null && ok "the last administrator is still there" || bad "the last administrator was deleted"
  expect "SUR logout" 0 'as tadmin xlin sur logout'
  expect "SUS logout" 0 'as tadmin xlin sus logout'
  expect "prompt after logout works" 0 'as tadmin xlin prompt'
  [ "$out" = "❯" ] && ok "prompt symbol is ❯ after logout" || bad "prompt symbol is '$out' after logout"
  expect "after logout a privileged command is denied again (exit 3)" 3 'as tadmin xlin service restart systemd-resolved'
  expect "environment variables do not change the prompt" 0 'as tuser env XLIN_PRIVILEGE=sur PS1="!" xlin prompt'
  [ "$out" = "❯" ] && ok "environment cannot forge the prompt" || bad "environment forged the prompt: '$out'"
  echo "expires=$(( $(date +%s) + 900 ))" >"/run/xlin/sessions/$tuid.sus"; chown "$tuid" "/run/xlin/sessions/$tuid.sus"
  expect "prompt with a user-owned session file works" 0 'as tuser xlin prompt'
  [ "$out" = "❯" ] && ok "a user-owned session file is not trusted" || bad "a user-owned session file was trusted: '$out'"
  rm -f "/run/xlin/sessions/$tuid.sus"
  expect "a password is not accepted as an argument (exit 2)" 2 'as tadmin xlin sus login --password hunter2'
  # Lockout: 5 wrong SUS passwords, then even the right one is refused; 3 wrong SUR passwords lock SUR.
  mkadmin tlock
  for i in 1 2 3 4 5; do login tlock sus "wrong-$i" >/dev/null 2>&1; done
  expect "SUS is locked after 5 wrong passwords (exit 3)" 3 'login tlock sus "$sus_pw-tlock"'
  for i in 1 2 3; do login tlock sur "wrong-$i" >/dev/null 2>&1; done
  expect "SUR is locked after 3 wrong passwords (exit 3)" 3 'login tlock sur "$sur_pw"'
  if journalctl -b --no-pager 2>/dev/null | grep -q -e "$sus_pw" -e "$sur_pw" -e 'wrong-password' -e 'wrong-[1-5]'; then bad "a password reached the journal"; else ok "no password in the journal"; fi
  rm -f /run/xlin/sessions/*
  for u in tadmin tlock tuser; do userdel -r "$u" >/dev/null 2>&1; done
  for u in sus-tadmin sus-tlock sur; do userdel "$u" >/dev/null 2>&1; done
  rm -rf /run/faillock/* 2>/dev/null; rm -f /tmp/as.py; unset sus_pw sur_pw
  getent passwd sur >/dev/null && bad "test accounts were not removed" || ok "test accounts and passwords removed"
fi

# X4c: the first-boot gate is installed (the real first boot is tested separately, see boot-x4c.py).
if [ -x /usr/lib/xlin/xlin-firstboot ]; then
  chk "first-boot setup unit is enabled" sh -c 'systemctl is-enabled --quiet xlinos-firstboot.service'
  chk "first-boot unit is skipped in a self-test boot, not failed" sh -c '[ "$(systemctl is-active xlinos-firstboot.service)" != failed ]'
  chk "every getty unit waits for the first-boot setup" sh -c 'for u in getty@.service serial-getty@.service console-getty.service container-getty@.service; do systemctl cat $u | grep -q "Requires=xlinos-firstboot.service" || exit 1; done'
  chk "no first-boot marker in the image" sh -c '[ ! -e /var/lib/xlinos/firstboot-done ]'
  chk "first-boot name and password rules (python)" python3 - <<'PYEOF'
import importlib.machinery, importlib.util
l = importlib.machinery.SourceFileLoader("fb", "/usr/lib/xlin/xlin-firstboot"); s = importlib.util.spec_from_loader("fb", l)
m = importlib.util.module_from_spec(s); l.exec_module(m)
assert m.check_name("madhav", {"alice": 1000}) is None
for bad in ["sur", "root", "sus-x", "1abc", "a b", "", "x" * 40, "alice", "systemd-x"]:
    assert m.check_name(bad, {"alice": 1000}), bad
assert m.check_password("short") and not m.check_password("long-enough")
PYEOF
fi

f=$(awk -F: '$1=="root"{print $2}' /etc/shadow)
case "$f" in '!'*|'*'*) ok "root account is locked" ;; *) bad "root account is not locked" ;; esac

say "DONE failures=$fail"
sync
systemctl poweroff
