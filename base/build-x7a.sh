#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# XlinOS base, step X7a: what the graphics drivers are built with and on: the X11 client libraries (also for X11
# programs later), CMake, LLVM with Clang, and the SPIR-V tools. Run on top of the X6a result:
#   LFS=/dir/with/the/X6a/result  base/build-x7a.sh        (normal user with sudo)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${LFS:?LFS must be set}"
[ "$(id -u)" != 0 ] || { echo "run as a normal user with sudo, not as root" >&2; exit 1; }
grep -q '^x6a=complete' "$LFS/.xlinos-x3b/BUILD-INFO" 2>/dev/null || { echo "X6a result not found in $LFS" >&2; exit 1; }
# shellcheck source=base/scripts/chroot-host.sh
source "$here/scripts/chroot-host.sh"
# shellcheck source=base/scripts/x7-fetch.sh
source "$here/scripts/x7-fetch.sh"

tmp=$(mktemp -d)
trap 'umount_kernfs; sudo rm -rf "$LFS/build/x7a"; rm -rf "$tmp"' EXIT
x7_fetch x7a "$tmp"
sudo install -m755 "$here/scripts/x7a-compile.sh" "$LFS/build/x7a/compile.sh"
mount_kernfs
run_in_chroot /build/x7a/compile.sh /build/x7a
echo "x7a=complete" | sudo tee -a "$LFS/.xlinos-x3b/BUILD-INFO" >/dev/null
echo "X7A COMPLETE"
