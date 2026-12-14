#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# XlinOS base, step X3b-2: the rest of LFS 13.1 (systemd) chapter 8 (8.33 Ncurses ... 8.85 Cleaning Up).
#   LFS=/dir/with/the/X3b-1/result  base/build-x3b2.sh    (run as a normal user with sudo)
# Needs the X3b-1 result in $LFS. Does NOT run package test suites (see base/README.md).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${LFS:?LFS must be set}"
[ "$(id -u)" != 0 ] || { echo "run as a normal user with sudo, not as root" >&2; exit 1; }
[ -e "$LFS/.xlinos-x3b/BUILD-INFO" ] || { echo "X3b-1 result not found in $LFS" >&2; exit 1; }
# shellcheck source=scripts/chroot-host.sh
. "$here/scripts/chroot-host.sh"

if [ -w "$LFS/sources" ]; then
  bash "$here/scripts/fetch-sources.sh" --list "$here/x3b2-sources.list"
fi

sudo chown -R 0:0 "$LFS"
install_chroot_scripts "$here"

trap 'umount_kernfs' EXIT
mount_kernfs
run_in_chroot /xlinos-base/scripts/in-chroot-x3b2.sh
