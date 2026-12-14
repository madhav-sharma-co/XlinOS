#!/bin/bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Smoke test of the X3b-2 result, run inside the chroot. Evidence only; not part of the LFS book.
set -u
fail=0
ok()  { echo "PASS: $*"; }
bad() { echo "FAIL: $*"; fail=1; }
chk() {
  local what=$1 out; shift
  if out=$("$@" 2>&1); then ok "$what"; else bad "$what"; printf '%s\n' "$out" | tail -n 5 | sed 's/^/    | /'; fi
}
export PATH=/usr/bin:/usr/sbin

grep -q '^x3b2=complete' /.xlinos-x3b/BUILD-INFO && ok "BUILD-INFO says x3b2 complete" || bad "BUILD-INFO"
[ ! -e /usr/lib64 ] && ok "/usr/lib64 absent" || bad "/usr/lib64 exists"
[ "$(readlink /lib64/ld-linux-x86-64.so.2)" = ../lib/ld-linux-x86-64.so.2 ] && ok "dynamic loader symlink" || bad "dynamic loader symlink"
n=$(find /usr/lib /usr/libexec -name '*.la' | wc -l); [ "$n" = 0 ] && ok "no .la files" || bad "$n .la files left"
n=$(find /usr -name "*-lfs-linux-gnu*" | wc -l); [ "$n" = 0 ] && ok "cross toolchain leftovers removed" || bad "$n cross toolchain leftovers"
[ -z "$(ls -A /tmp)" ] && ok "/tmp empty" || bad "/tmp not empty"
[ ! -s /etc/machine-id ] && ok "/etc/machine-id empty (created at first boot)" || bad "/etc/machine-id not empty"
ls /usr/lib/libc.so.6.dbg >/dev/null 2>&1 && ok "separate debug file kept for glibc" || bad "libc.so.6.dbg missing"
file -L /usr/bin/bash | grep -q 'stripped' && ok "bash is stripped" || bad "bash not stripped"
file -L /usr/bin/bash | grep -q 'not stripped' && bad "bash reported 'not stripped'"

# toolchain still works after stripping
mkdir -p /tmp/smoke && cd /tmp/smoke
printf '%s\n' '#include <stdio.h>' 'int main(void){ puts("c ok"); return 7; }' > t.c
gcc t.c -o t && { ./t; [ $? = 7 ] && ok "C compile+run" || bad "C exit code"; } || bad "C compile"
printf '%s\n' '#include <iostream>' 'int main(){ std::cout<<"c++ ok"<<std::endl; }' > t.cc
g++ t.cc -o tcc && ./tcc | grep -q 'c++ ok' && ok "C++ compile+run" || bad "C++ compile+run"

# versions of the packages built here
chk "ncurses 6.6 (ncursesw6-config)" sh -c 'ncursesw6-config --version | grep -q 6.6'
chk "bash 5.3"        sh -c 'bash --version | head -n1 | grep -q 5.3'
chk "coreutils 9.11"  sh -c 'ls --version | head -n1 | grep -q 9.11'
chk "grep/sed/gzip/tar/make/patch/diff/find" sh -c 'grep --version && sed --version && gzip --version && tar --version && make --version && patch --version && diff --version && find --version'
chk "perl 5.44"       sh -c 'perl -e "print \$^V" | grep -q 5.44'
chk "autoconf/automake/libtool/m4" sh -c 'autoconf --version && automake --version && libtoolize --version && m4 --version'
chk "gperf/gdbm/expat (xmlwf)"  sh -c 'gperf --version && xmlwf -h; test -e /usr/lib/libgdbm.so && test -e /usr/lib/libexpat.so'
chk "openssl 4.0.1"   sh -c 'openssl version | grep -q "OpenSSL 4.0.1"'
chk "openssl sha256"  sh -c 'echo -n abc | openssl dgst -sha256 | grep -q ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'
chk "libelf present"  test -e /usr/lib/libelf.so
chk "sqlite3 works"   sh -c 'echo "select 1+1;" | sqlite3 | grep -qx 2'
chk "python 3.14.7"   sh -c 'python3 --version | grep -q "3.14.7"'
chk "python ssl/bz2/lzma/sqlite3/zlib/ctypes/decimal/expat" python3 -c 'import ssl,bz2,lzma,sqlite3,zlib,ctypes,decimal,hashlib,xml.parsers.expat; assert ssl.OPENSSL_VERSION.startswith("OpenSSL 4"), ssl.OPENSSL_VERSION; assert str(decimal.Decimal("1.1")+decimal.Decimal("2.2"))=="3.3"'
chk "pip lists wheel/setuptools/packaging/flit_core/meson/markupsafe/jinja2" sh -c 'pip3 list 2>/dev/null | grep -iE "^(wheel|setuptools|packaging|flit_core|meson|markupsafe|jinja2) " | wc -l | grep -qx 7'
chk "meson 1.12.0"    sh -c 'meson --version | grep -qx 1.12.0'
chk "jinja2 renders"  python3 -c 'import jinja2; assert jinja2.Template("{{x}}!").render(x="ok")=="ok!"'
chk "kmod (modprobe/depmod)" sh -c 'kmod --version && modprobe --version'
chk "groff/nroff"     sh -c 'echo ".TH X 1" | groff -man -Tutf8'
chk "grub tools"      sh -c 'grub-install --version && grub-mkimage --version'
chk "grub x86_64-efi + i386-pc modules" sh -c 'test -d /usr/lib/grub/x86_64-efi && test -d /usr/lib/grub/i386-pc'
chk "iproute2 (ip)"   sh -c 'ip -V && ss -V'
chk "kbd (loadkeys)"  loadkeys --version
chk "vim runs, vi link" sh -c 'vim --version | head -n1 && test -L /usr/bin/vi && test -f /etc/vimrc'
chk "texinfo (makeinfo)" makeinfo --version
chk "man-db (man)"    sh -c 'man --version && command -v mandb'
chk "procps-ng (ps/free/watch)" sh -c 'ps --version && free -V && watch --version'
chk "inetutils (ifconfig/hostname)" sh -c 'test -x /usr/sbin/ifconfig && hostname --version'
chk "less"            less --version
chk "psmisc (killall/fuser)" sh -c 'killall --version && fuser --version'
chk "util-linux (mount/lsblk/kill)" sh -c 'mount --version && lsblk --version && /usr/bin/kill -V'
chk "e2fsprogs (mke2fs)" sh -c 'mke2fs -V && e2fsck -V'
chk "mke2fs makes an ext4 image" sh -c 'truncate -s 16M /tmp/smoke/e.img && mke2fs -q -t ext4 -F /tmp/smoke/e.img && e2fsck -fn /tmp/smoke/e.img'

# systemd and D-Bus
chk "systemd 261 (systemctl)" sh -c 'systemctl --version | head -n1 | grep -q 261'
chk "systemd PID 1 binary is an ELF" sh -c 'file -L /usr/lib/systemd/systemd | grep -q ELF'
chk "systemd-analyze verify of a unit" sh -c 'printf "[Service]\nExecStart=/usr/bin/true\n" > /tmp/smoke/t.service && systemd-analyze verify /tmp/smoke/t.service'
chk "udevadm"         udevadm --version
chk "journalctl, systemd-tmpfiles, systemd-machine-id-setup present" sh -c 'journalctl --version && systemd-tmpfiles --version && test -x /usr/bin/systemd-machine-id-setup'
chk "default.target set" test -L /usr/lib/systemd/system/default.target
chk "dbus-daemon / dbus-send" sh -c 'dbus-daemon --version && test -x /usr/bin/dbus-send'
chk "man pages for systemd installed" test -e /usr/share/man/man1/systemctl.1

# no unresolved shared libraries in the main binaries
miss=$(for f in /usr/bin/* /usr/sbin/* /usr/lib/systemd/systemd; do
         [ -f "$f" ] && file -L "$f" | grep -q ELF && ldd "$f" 2>/dev/null | grep -H --label="$f" 'not found'
       done)
[ -z "$miss" ] && ok "no 'not found' shared libraries in /usr/bin, /usr/sbin, systemd" || { bad "unresolved libraries"; echo "$miss" | head -n 20; }

# the root account must stay locked
f=$(awk -F: '$1=="root"{print $2}' /etc/shadow 2>/dev/null)
case "$f" in
  '!'*|'*'*) ok "root password field is locked (${f:0:3})" ;;
  *)         bad "root password field is not locked (length ${#f})" ;;
esac
getent passwd tester >/dev/null 2>&1 && bad "tester user exists" || ok "no tester user"

cd / && rm -rf /tmp/smoke
[ "$fail" = 0 ] && echo "X3B2 SMOKE: PASS" || { echo "X3B2 SMOKE: FAIL"; exit 1; }
