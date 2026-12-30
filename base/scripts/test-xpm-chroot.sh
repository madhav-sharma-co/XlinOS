#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs scripts/test-xpm.sh inside the finished base tree (as its root), then removes what the test added.
#   LFS=/dir/with/the/base  base/scripts/test-xpm-chroot.sh      (normal user with sudo; after packing the base)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${LFS:?LFS must be set}"
# shellcheck source=base/scripts/chroot-host.sh
source "$here/chroot-host.sh"
cleanup() {
  run_in_chroot -c 'userdel xpmtest 2>/dev/null; rm -f /tmp/test-xpm.sh' || true
  umount_kernfs
  sudo umount "$LFS"
}
# xpm checks free space per mount point, so the root of the chroot has to be one
sudo mount --bind "$LFS" "$LFS"
trap cleanup EXIT
mount_kernfs
sudo install -m755 "$here/test-xpm.sh" "$LFS/tmp/test-xpm.sh"
run_in_chroot /tmp/test-xpm.sh
