#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# XlinOS base, step X3b-1: LFS 13.1 (systemd) chapter 7 and chapter 8 up to the final GCC.
#   LFS=/dir/with/the/X3a/result  base/build-x3b1.sh    (run as a normal user with sudo)
# Needs the X3a result in $LFS. Does NOT run package test suites (see base/README.md).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${LFS:?LFS must be set}"
[ "$(id -u)" != 0 ] || { echo "run as a normal user with sudo, not as root" >&2; exit 1; }
[ -e "$LFS/.xlinos-x3a/BUILD-INFO" ] || { echo "X3a result not found in $LFS" >&2; exit 1; }
# shellcheck source=scripts/chroot-host.sh
. "$here/scripts/chroot-host.sh"

if [ -w "$LFS/sources" ]; then
  bash "$here/scripts/fetch-sources.sh"
  bash "$here/scripts/fetch-sources.sh" --list "$here/x3b1-sources.list"
fi

# 7.2 Changing Ownership: nothing may stay owned by a host user id. XLINOS: the whole tree is
# changed (the X3a result is owned by the CI user, not by an "lfs" user as in the book).
sudo chown -R 0:0 "$LFS"
install_chroot_scripts "$here"

trap 'umount_kernfs' EXIT
mount_kernfs
run_in_chroot /xlinos-base/scripts/in-chroot-x3b1.sh
