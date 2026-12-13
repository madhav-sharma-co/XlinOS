#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Smoke test of the X3a result. Not part of LFS chapter 6; it is evidence that the
# temporary tools run and that the new compiler can build and run a program on the target.
#   LFS=... base/scripts/smoke-x3a.sh      (needs sudo for one chroot call)
set -euo pipefail
: "${LFS:?LFS must be set}"
tgt="$(uname -m)-lfs-linux-gnu"
fail=0
ok()  { echo "PASS: $*"; }
bad() { echo "FAIL: $*"; fail=1; }

[ -e "$LFS/.xlinos-x3a/BUILD-INFO" ] && ok "BUILD-INFO present" || bad "BUILD-INFO missing"

ver=$("$LFS/tools/bin/$tgt-gcc" -dumpfullversion)
[ "$ver" = 16.2.0 ] && ok "cross gcc is $ver" || bad "cross gcc version '$ver'"

for b in bash sh ls cat sed grep gawk make patch tar xz gzip find diff file m4 ld as gcc g++ cc ar ranlib; do
  p="$LFS/usr/bin/$b"
  if [ ! -e "$p" ] && [ ! -L "$p" ]; then bad "missing $p"; continue; fi
  tgtfile=$(readlink -f "$p" 2>/dev/null || true)
  # symlinks like sh -> bash resolve inside the target tree only when relative; skip absolute ones
  case "$tgtfile" in "$LFS"/*) ;; *) tgtfile=$p ;; esac
  if [ -L "$p" ]; then ok "$b is a symlink"; continue; fi
  m=$(readelf -h "$tgtfile" 2>/dev/null | sed -n 's/^ *Machine: *//p')
  case "$m" in *X86-64*) ok "$b is x86-64 ELF" ;; *) bad "$b machine='$m'" ;; esac
done

# Run inside the new tree with a plain chroot (no mounts, no /dev); only this one call needs root.
sudo mkdir -p "$LFS/tmp" "$LFS/dev" && sudo chmod 1777 "$LFS/tmp"
# bash needs /dev/null; create just that node (no bind mounts) and remove it afterwards
[ -e "$LFS/dev/null" ] || sudo mknod -m 666 "$LFS/dev/null" c 1 3
if sudo chroot "$LFS" /usr/bin/env -i HOME=/root TERM=dumb PATH=/usr/bin:/usr/sbin /bin/bash -eu <<'EOS'
echo "bash: $BASH_VERSION"
ls / >/dev/null
gcc --version | head -n1
ld --version | head -n1
printf '%s\n' 'int main(void){return 42;}' > /tmp/t.c
gcc /tmp/t.c -o /tmp/t
rc=0; /tmp/t || rc=$?
[ "$rc" = 42 ] || { echo "compiled C program returned $rc"; exit 1; }
echo "C program built and run (exit 42 as expected)"
printf '%s\n' '#include <iostream>' 'int main(){ std::cout << "c++ ok" << std::endl; }' > /tmp/t.cc
g++ /tmp/t.cc -o /tmp/tcc
/tmp/tcc
echo "sed/grep/gawk: $(echo abc | sed s/b/X/ | grep -c aXc) $(echo 1 2 | gawk '{print $1+$2}')"
EOS
then ok "chroot run: bash, gcc, g++ compile+run"; else bad "chroot run failed"; fi
sudo rm -rf "$LFS"/tmp/* "$LFS/dev/null"

[ "$fail" = 0 ] && echo "X3A SMOKE: PASS" || { echo "X3A SMOKE: FAIL"; exit 1; }
