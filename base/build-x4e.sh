#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# XlinOS base, step X4e: installer support. Builds dosfstools (mkfs.fat, needed to make the EFI partition) in the
# chroot and installs the installer programs and their boot target. Run on top of the X4d result:
#   LFS=/dir/with/the/X4d/result  base/build-x4e.sh        (normal user with sudo)
# The source is downloaded over HTTPS and checked against both checksums below before it is unpacked
# (MD5 as printed in the BLFS book; SHA-256 computed from the same file).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${LFS:?LFS must be set}"
[ "$(id -u)" != 0 ] || { echo "run as a normal user with sudo, not as root" >&2; exit 1; }
grep -q '^x4d=complete' "$LFS/.xlinos-x3b/BUILD-INFO" 2>/dev/null || { echo "X4d result not found in $LFS" >&2; exit 1; }
# shellcheck source=base/scripts/chroot-host.sh
source "$here/scripts/chroot-host.sh"

ver=4.2
url=https://github.com/dosfstools/dosfstools/releases/download/v$ver/dosfstools-$ver.tar.gz
md5=49c8e457327dc61efab5b115a27b087a
sha256=64926eebf90092dca21b14259a5301b7b98e7b1943e8a201c7d726084809b527
tmp=$(mktemp -d)
trap 'umount_kernfs; sudo rm -rf "$LFS/build/x4e"; rm -rf "$tmp"' EXIT
curl --fail --location --proto '=https' --retry 4 --retry-all-errors -o "$tmp/dosfstools.tar.gz" "$url"
echo "$md5  $tmp/dosfstools.tar.gz" | md5sum -c -
echo "$sha256  $tmp/dosfstools.tar.gz" | sha256sum -c -

sudo install -d "$LFS/build/x4e"
sudo tar -xzf "$tmp/dosfstools.tar.gz" -C "$LFS/build/x4e" --no-same-owner
mount_kernfs
run_in_chroot -euc "cd /build/x4e/dosfstools-$ver
  ./configure --prefix=/usr --enable-compat-symlinks --mandir=/usr/share/man --docdir=/usr/share/doc/dosfstools-$ver
  make
  make install
  mkfs.fat --help >/dev/null"

for f in xlin-install xlin-install-disk xlin-install-system xlin-boot-entry; do
  python3 -c 'import sys; compile(open(sys.argv[1]).read(), sys.argv[1], "exec")' "$here/installer/$f"
  sudo install -Dm755 "$here/installer/$f" "$LFS/usr/lib/xlin/installer/$f"
done
sudo install -Dm644 "$here/image/xlinos-install.target" "$LFS/usr/lib/systemd/system/xlinos-install.target"
sudo install -Dm644 "$here/image/xlinos-install.service" "$LFS/usr/lib/systemd/system/xlinos-install.service"
sudo install -d "$LFS/usr/lib/systemd/system/xlinos-install.target.wants"
sudo ln -sfn ../xlinos-install.service "$LFS/usr/lib/systemd/system/xlinos-install.target.wants/xlinos-install.service"
# every program the installer calls must be in the base
# shellcheck disable=SC2016  # $p is for the shell in the chroot
run_in_chroot -euc 'for p in sfdisk lsblk findmnt blockdev mkfs.fat mkfs.ext4 mount umount tar zstd chroot udevadm dmesg systemctl; do
  command -v "$p" >/dev/null || { echo "the base lacks $p" >&2; exit 1; }
done'
echo "x4e=complete" | sudo tee -a "$LFS/.xlinos-x3b/BUILD-INFO" >/dev/null
echo "X4E COMPLETE"
