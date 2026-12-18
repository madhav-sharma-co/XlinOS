#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# XlinOS base, step X4a: Linux-PAM, shadow rebuilt with PAM, and the PAM files for console login.
#   LFS=/dir/with/the/X3b-2/result  base/build-x4a.sh    (run as a normal user with sudo)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${LFS:?LFS must be set}"
[ "$(id -u)" != 0 ] || { echo "run as a normal user with sudo, not as root" >&2; exit 1; }
grep -q '^x3b2=complete' "$LFS/.xlinos-x3b/BUILD-INFO" 2>/dev/null || { echo "X3b-2 result not found in $LFS" >&2; exit 1; }
# shellcheck source=scripts/chroot-host.sh
. "$here/scripts/chroot-host.sh"
if [ -w "$LFS/sources" ]; then
  bash "$here/scripts/fetch-extra-sources.sh"
  bash "$here/scripts/fetch-sources.sh" shadow-4.20.2.tar.xz   # already pinned (LFS list); rebuilt with PAM
fi
sudo chown -R 0:0 "$LFS"
install_chroot_scripts "$here"
trap 'umount_kernfs' EXIT
mount_kernfs
run_in_chroot /xlinos-base/scripts/in-chroot-x4a.sh
