#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# XlinOS base, step X6d: the XlinOS logo while the computer powers on and off (Plymouth with XlinOS's own theme).
# Run on top of the X6c result:
#   LFS=/dir/with/the/X6c/result  base/build-x6d.sh        (normal user with sudo)
# The source is the unchanged upstream archive from Ubuntu's package archive, checked against the checksum of the
# file that matched Ubuntu's signed index.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${LFS:?LFS must be set}"
[ "$(id -u)" != 0 ] || { echo "run as a normal user with sudo, not as root" >&2; exit 1; }
grep -q '^x6c=complete' "$LFS/.xlinos-x3b/BUILD-INFO" 2>/dev/null || { echo "X6c result not found in $LFS" >&2; exit 1; }
# shellcheck source=base/scripts/chroot-host.sh
source "$here/scripts/chroot-host.sh"

archive=plymouth_24.004.60+git20250831.4a3c171d.orig.tar.xz
hash=3e00abe6416b42fe6f1616269baec73d206b75656f554614b130b8bcd7f6b45e49c1f69b9bca0480d8a5e8c355a2d55fef3f59af707220bcc9154dc3099321e0
tmp=$(mktemp -d)
trap 'umount_kernfs; sudo rm -rf "$LFS/build/x6d"; rm -rf "$tmp"' EXIT
curl --fail --location --proto '=https' --retry 4 --retry-all-errors -o "$tmp/$archive" \
  "https://archive.ubuntu.com/ubuntu/pool/main/p/plymouth/$archive"
echo "$hash  $tmp/$archive" | sha512sum -c -
# the directory name carries the version: Plymouth's build reads it from there
sudo install -d "$LFS/build/x6d/plymouth-24.004.60"
sudo tar -xf "$tmp/$archive" -C "$LFS/build/x6d/plymouth-24.004.60" --strip-components=1 --no-same-owner
sudo cp -r "$here/image/splash" "$LFS/build/x6d/splash"
sudo install -m755 "$here/scripts/x6d-compile.sh" "$LFS/build/x6d/compile.sh"
sudo install -m755 "$here/scripts/test-x6d.sh" "$LFS/build/x6d/test.sh"
mount_kernfs
run_in_chroot /build/x6d/compile.sh /build/x6d
run_in_chroot -euc 'ldconfig
  /build/x6d/test.sh'
echo "x6d=complete" | sudo tee -a "$LFS/.xlinos-x3b/BUILD-INFO" >/dev/null
echo "X6D COMPLETE"
