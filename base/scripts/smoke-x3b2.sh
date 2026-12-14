#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Host wrapper: mount the virtual file systems, run the in-chroot X3b-2 smoke test, unmount.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
: "${LFS:?LFS must be set}"
# shellcheck source=chroot-host.sh
. "$here/scripts/chroot-host.sh"
grep -q '^x3b2=complete' "$LFS/.xlinos-x3b/BUILD-INFO" 2>/dev/null || { echo "X3b-2 result not found in $LFS" >&2; exit 1; }
install_chroot_scripts "$here"
trap 'umount_kernfs' EXIT
mount_kernfs
run_in_chroot /xlinos-base/scripts/in-chroot-smoke-x3b2.sh
