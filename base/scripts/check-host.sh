#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Check that the build host has what LFS 13.1 chapter 2 asks for (presence-level check).
set -u
fail=0
need() { command -v "$1" >/dev/null 2>&1 || { echo "MISSING host tool: $1"; fail=1; }; }
for t in bash ld bison gcc g++ make m4 patch perl python3 sed tar makeinfo xz gawk curl md5sum sha256sum readelf find; do need "$t"; done
[ "$(uname -m)" = x86_64 ] || { echo "only x86_64 is supported by X3a (found $(uname -m))"; fail=1; }
sh_target=$(readlink -f /bin/sh)
case "$sh_target" in */bash) ;; *) echo "/bin/sh must be bash (is $sh_target)"; fail=1;; esac
awk_target=$(readlink -f "$(command -v awk)")
case "$awk_target" in *gawk*) ;; *) echo "awk must be gawk (is $awk_target)"; fail=1;; esac
echo "host: $(uname -srm); gcc $(gcc -dumpversion); bash ${BASH_VERSION}; /bin/sh -> $sh_target; awk -> $awk_target"
exit "$fail"
