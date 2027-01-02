#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# XlinOS base, step X7: add the graphics drivers, built by X7a and X7b, to the base and test them there:
#   LFS=/dir/with/the/X6/result  base/build-x7.sh X7-LAYER.tar.zst     (normal user with sudo)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${LFS:?LFS must be set}"
layer=${1:?give the X7 layer}
[ "$(id -u)" != 0 ] || { echo "run as a normal user with sudo, not as root" >&2; exit 1; }
grep -q '^x6a=complete' "$LFS/.xlinos-x3b/BUILD-INFO" 2>/dev/null || { echo "X6a result not found in $LFS" >&2; exit 1; }
# shellcheck source=base/scripts/chroot-host.sh
source "$here/scripts/chroot-host.sh"
trap 'umount_kernfs; sudo rm -rf "$LFS/build/x7"' EXIT
zstd -dc "$layer" | sudo tar -x -p --numeric-owner -C "$LFS"
sudo install -d "$LFS/build/x7"
sudo install -m755 "$here/scripts/test-x7.sh" "$LFS/build/x7/test.sh"
sudo install -m644 "$here/scripts/x7-egl-test.c" "$LFS/build/x7/egl-test.c"
mount_kernfs
run_in_chroot -euc 'ldconfig
  /build/x7/test.sh /build/x7/egl-test.c'
echo "x7=complete" | sudo tee -a "$LFS/.xlinos-x3b/BUILD-INFO" >/dev/null
echo "X7 COMPLETE"
