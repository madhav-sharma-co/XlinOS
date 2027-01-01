#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# XlinOS base, step X6c: login sessions. The desktop asks systemd-logind for the screen and the keyboard, and that
# needs pam_systemd, so systemd is built once more, from the same pinned source, now that Linux-PAM exists.
#   LFS=/dir/with/the/X6b/result  base/build-x6c.sh        (normal user with sudo)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${LFS:?LFS must be set}"
[ "$(id -u)" != 0 ] || { echo "run as a normal user with sudo, not as root" >&2; exit 1; }
grep -q '^x6b=complete' "$LFS/.xlinos-x3b/BUILD-INFO" 2>/dev/null || { echo "X6b result not found in $LFS" >&2; exit 1; }
# shellcheck source=base/scripts/chroot-host.sh
source "$here/scripts/chroot-host.sh"

archive=systemd-261.2.tar.gz
url=$(grep "/$archive\$" "$here/upstream/lfs-13.1-systemd.urls")
hash=$(awk -v name="$archive" '$2 == name {print $1}' "$here/sources.sha256")
[ -n "$url" ] && [ -n "$hash" ] || { echo "no pinned source for $archive" >&2; exit 1; }
tmp=$(mktemp -d)
trap 'umount_kernfs; sudo rm -rf "$LFS/build/x6c"; rm -rf "$tmp"' EXIT
curl --fail --location --proto '=https' --retry 4 --retry-all-errors -o "$tmp/$archive" "$url"
echo "$hash  $tmp/$archive" | sha256sum -c -
sudo install -d "$LFS/build/x6c/systemd"
sudo tar -xf "$tmp/$archive" -C "$LFS/build/x6c/systemd" --strip-components=1 --no-same-owner
sudo install -m755 "$here/scripts/x6c-compile.sh" "$LFS/build/x6c/compile.sh"
mount_kernfs
run_in_chroot /build/x6c/compile.sh /build/x6c
echo "x6c=complete" | sudo tee -a "$LFS/.xlinos-x3b/BUILD-INFO" >/dev/null
echo "X6C COMPLETE"
