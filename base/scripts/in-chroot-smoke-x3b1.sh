#!/bin/bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Smoke test of the X3b-1 result, run inside the chroot. Evidence only; not part of the LFS book.
set -u
fail=0
ok()  { echo "PASS: $*"; }
bad() { echo "FAIL: $*"; fail=1; }
chk() { local what=$1; shift; if "$@" >/dev/null 2>&1; then ok "$what"; else bad "$what"; fi; }

[ -e /.xlinos-x3b/BUILD-INFO ] && ok "BUILD-INFO present" || bad "BUILD-INFO missing"
[ ! -e /tools ]    && ok "/tools removed"            || bad "/tools still exists"
[ ! -e /usr/lib64 ] && ok "/usr/lib64 absent (LFS requires this)" || bad "/usr/lib64 exists"
[ "$(readlink /lib64/ld-linux-x86-64.so.2)" = ../lib/ld-linux-x86-64.so.2 ] && ok "dynamic loader symlink" || bad "dynamic loader symlink"

export PATH=/usr/bin:/usr/sbin
ver=$(gcc -dumpfullversion); [ "$ver" = 16.2.0 ] && ok "gcc $ver (native, final)" || bad "gcc version '$ver'"
[ "$(gcc -dumpmachine)" = x86_64-pc-linux-gnu ] && ok "gcc target x86_64-pc-linux-gnu" || bad "gcc target $(gcc -dumpmachine)"
ld --version | head -n1 | grep -q 2.47 && ok "ld 2.47" || bad "ld version"
ldd --version | head -n1 | grep -q 2.44 && ok "glibc 2.44" || bad "glibc version"

mkdir -p /tmp/smoke && cd /tmp/smoke
printf '%s\n' '#include <stdio.h>' 'int main(void){ puts("c ok"); return 7; }' > t.c
gcc t.c -o t && { ./t; [ $? = 7 ] && ok "C compile+run" || bad "C program exit code"; } || bad "C compile"
printf '%s\n' '#include <iostream>' '#include <string>' 'int main(){ std::string s="c++ ok"; std::cout<<s<<std::endl; }' > t.cc
g++ t.cc -o tcc && ./tcc | grep -q 'c++ ok' && ok "C++ compile+run" || bad "C++ compile+run"
printf '%s\n' '#include <pthread.h>' '#include <stdio.h>' 'static void*f(void*a){return a;}' 'int main(){pthread_t t;void*r;pthread_create(&t,0,f,(void*)5);pthread_join(t,&r);return r==(void*)5?0:1;}' > th.c
gcc th.c -o th -pthread && ./th && ok "pthread program" || bad "pthread program"

chk "python3 runs"            python3 -c 'import sys,zlib,hashlib; print(sys.version)'
chk "perl runs"               perl -e 'print "perl ok\n"'
chk "make runs"               make --version
chk "bison/flex/m4/bc run"    sh -c 'bison --version && flex --version && m4 --version && echo 1+2 | bc'
chk "ninja runs"              ninja --version
chk "pkgconf runs"            pkg-config --version
chk "xz/zstd/lz4/bzip2 work"  sh -c 'echo x | xz | xz -d && echo x | zstd -q | zstd -dq && echo x | lz4 -q | lz4 -dq && echo x | bzip2 | bzip2 -d'
chk "file runs"               file /usr/bin/bash
chk "locale C.UTF-8 exists"   sh -c 'locale -a | grep -qi "^c.utf-\?8$"'
chk "root in passwd"          getent passwd root
chk "shadow tools run"        sh -c 'pwck -r; useradd --help'
chk "libcap/acl/attr present" sh -c 'getcap -h; getfacl --version; getfattr --version'
chk "/etc/localtime set"      test -e /etc/localtime
# the root account must not have a usable password (none is set in X3b-1). Only a short, non-secret
# field is ever printed.
f=$(awk -F: '$1=="root"{print $2}' /etc/shadow 2>/dev/null)
case "$f" in
  '!'*|'*'*) ok "root password field is locked (${f:0:3})" ;;
  '')        bad "root has an EMPTY password field" ;;
  *)         if [ "${#f}" -le 3 ]; then bad "root password field is '$f'"; else bad "root password field looks like a hash (length ${#f})"; fi ;;
esac
# NOTE: libtool .la files are removed at the end of chapter 8 (X3b-2), not checked here.

cd / && rm -rf /tmp/smoke
[ "$fail" = 0 ] && echo "X3B1 SMOKE: PASS" || { echo "X3B1 SMOKE: FAIL"; exit 1; }
