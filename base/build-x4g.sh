#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# XlinOS base, step X4g: Wi-Fi. Builds iwd in the chroot and adds Intel Wi-Fi firmware and the wireless regulatory
# database. Run on top of the X4f result:
#   LFS=/dir/with/the/X4f/result  base/build-x4g.sh        (normal user with sudo)
# Everything is downloaded over HTTPS from Ubuntu's package archive (release pockets, which never change) and checked
# against the SHA-256 listed in Ubuntu's signed index; iwd and wireless-regdb are the unchanged upstream archives.
# The Intel firmware is CLOSED SOURCE: redistributable in binary form under LICENCE.iwlwifi_firmware, which is
# installed with it. The kernel driver (iwlwifi) is part of the Xlin kernel package.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${LFS:?LFS must be set}"
[ "$(id -u)" != 0 ] || { echo "run as a normal user with sudo, not as root" >&2; exit 1; }
grep -q '^x4f=complete' "$LFS/.xlinos-x3b/BUILD-INFO" 2>/dev/null || { echo "X4f result not found in $LFS" >&2; exit 1; }
# shellcheck source=base/scripts/chroot-host.sh
source "$here/scripts/chroot-host.sh"

pool=https://archive.ubuntu.com/ubuntu/pool
tmp=$(mktemp -d)
trap 'umount_kernfs; sudo rm -rf "$LFS/build/x4g"; rm -rf "$tmp"' EXIT
get() {  # get FILE SHA256 URL
  curl --fail --location --proto '=https' --retry 4 --retry-all-errors -o "$tmp/$1" "$3"
  echo "$2  $tmp/$1" | sha256sum -c -
}
get iwd.tar.xz 640bff22540e1714f71772a83123aff6f810b7eb9d7d6df1e10fb2695beb5115 "$pool/universe/i/iwd/iwd_3.10.orig.tar.xz"
get regdb.tar.gz d7b4bcc83e9c136a241b20249582ddbd44556bd9c2f856818602269c73fe0185 "$pool/main/w/wireless-regdb/wireless-regdb_2026.02.04.orig.tar.gz"
get firmware.deb 7b2d9bdf5a4b494d6200f6b925508530f6c8e67ee6e2e4d5dcd79b8d2f281f5f \
  "$pool/main/l/linux-firmware/linux-firmware_20240318.git3b128b60-0ubuntu2_amd64.deb"

# Intel cards of laptops: 3168, 7265D, 8260, 8265 (Dell Latitude 7390), 9000/9260 and AX200
firmware="iwlwifi-3168-29 iwlwifi-7265D-29 iwlwifi-8000C-36 iwlwifi-8265-36
  iwlwifi-9000-pu-b0-jf-b0-46 iwlwifi-9260-th-b0-jf-b0-46 iwlwifi-cc-a0-77"
mkdir "$tmp/fw"
members=()
for f in $firmware; do members+=("./lib/firmware/$f.ucode.zst"); done
dpkg-deb --fsys-tarfile "$tmp/firmware.deb" |
  tar -x -C "$tmp/fw" "${members[@]}" ./usr/share/doc/linux-firmware/licenses/LICENCE.iwlwifi_firmware.gz
for f in $firmware; do
  # a plain file: a link to something not copied would be useless
  if [ ! -f "$tmp/fw/lib/firmware/$f.ucode.zst" ] || [ -L "$tmp/fw/lib/firmware/$f.ucode.zst" ]; then
    echo "$f is not a regular file in the firmware package" >&2; exit 1
  fi
  sudo install -Dm644 "$tmp/fw/lib/firmware/$f.ucode.zst" "$LFS/usr/lib/firmware/$f.ucode.zst"
done
gzip -dc "$tmp/fw/usr/share/doc/linux-firmware/licenses/LICENCE.iwlwifi_firmware.gz" >"$tmp/LICENCE.iwlwifi_firmware"
sudo install -Dm644 "$tmp/LICENCE.iwlwifi_firmware" "$LFS/usr/share/doc/iwlwifi-firmware/LICENCE.iwlwifi_firmware"

tar -xzf "$tmp/regdb.tar.gz" -C "$tmp"
for f in regulatory.db regulatory.db.p7s; do
  sudo install -Dm644 "$tmp/wireless-regdb-2026.02.04/$f" "$LFS/usr/lib/firmware/$f"
done
sudo install -Dm644 "$tmp/wireless-regdb-2026.02.04/LICENSE" "$LFS/usr/share/doc/wireless-regdb/LICENSE"

sudo install -d "$LFS/build/x4g"
sudo tar -xJf "$tmp/iwd.tar.xz" -C "$LFS/build/x4g" --no-same-owner
mount_kernfs
run_in_chroot -euc 'cd /build/x4g/iwd-3.10
  ./configure --prefix=/usr --sysconfdir=/etc --localstatedir=/var --libexecdir=/usr/lib/iwd --disable-manual-pages \
    --with-systemd-unitdir=/usr/lib/systemd/system --with-systemd-networkdir=/usr/lib/systemd/network \
    --with-systemd-modloaddir=/usr/lib/modules-load.d --with-dbus-datadir=/usr/share
  make
  make install
  systemctl enable iwd.service
  /usr/lib/iwd/iwd --version'
sudo install -Dm644 "$here/image/iwd-dbus.conf" "$LFS/usr/share/dbus-1/system.d/iwd-dbus.conf"
sudo install -Dm644 "$here/image/25-wireless.network" "$LFS/etc/systemd/network/25-wireless.network"
grep -q '^xlin-admin:' "$LFS/etc/group" || { echo "the xlin-admin group is missing" >&2; exit 1; }
echo "x4g=complete" | sudo tee -a "$LFS/.xlinos-x3b/BUILD-INFO" >/dev/null
echo "X4G COMPLETE"
