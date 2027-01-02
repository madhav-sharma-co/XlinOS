#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# XlinOS base, step X7b: Mesa, the graphics drivers: Intel graphics, virtual machines (virgl) and drawing by the
# processor (llvmpipe). Run on top of the X7a result:
#   LFS=/dir/with/the/X7a/result  base/build-x7b.sh        (normal user with sudo)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${LFS:?LFS must be set}"
[ "$(id -u)" != 0 ] || { echo "run as a normal user with sudo, not as root" >&2; exit 1; }
grep -q '^x7a=complete' "$LFS/.xlinos-x3b/BUILD-INFO" 2>/dev/null || { echo "X7a result not found in $LFS" >&2; exit 1; }
# shellcheck source=base/scripts/chroot-host.sh
source "$here/scripts/chroot-host.sh"
# shellcheck source=base/scripts/x7-fetch.sh
source "$here/scripts/x7-fetch.sh"

tmp=$(mktemp -d)
trap 'umount_kernfs; sudo rm -rf "$LFS/build/x7b"; rm -rf "$tmp"' EXIT
x7_fetch x7b "$tmp"
sudo install -m755 "$here/scripts/x7b-compile.sh" "$LFS/build/x7b/compile.sh"
sudo install -m755 "$here/scripts/test-x7.sh" "$LFS/build/x7b/test.sh"
sudo install -m644 "$here/scripts/x7-egl-test.c" "$LFS/build/x7b/egl-test.c"
mount_kernfs
run_in_chroot /build/x7b/compile.sh /build/x7b
run_in_chroot /build/x7b/test.sh /build/x7b/egl-test.c
echo "x7b=complete" | sudo tee -a "$LFS/.xlinos-x3b/BUILD-INFO" >/dev/null
echo "X7B COMPLETE"
