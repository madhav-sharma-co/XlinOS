#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Make the installer USB stick image from the packed base (with X4e) and a verified kernel package:
#   sudo base/build-usb-image.sh xlinos-base.tar.zst KERNEL_PKG_DIR OUT_DIR
# Produces $OUT_DIR/xlinos-installer.img and .img.zst with its .sha256. Host tools: python3, sfdisk, mkfs.fat,
# mkfs.ext4, zstd. Write it to a stick of 8 GB or more (this ERASES the stick, check the device name twice):
#   zstd -dc xlinos-installer.img.zst | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
[ $# = 3 ] || { echo "usage: $0 ARCHIVE KERNEL_PKG_DIR OUT_DIR" >&2; exit 2; }
[ "$(id -u)" = 0 ] || { echo "must run as root (it mounts the image)" >&2; exit 1; }
archive=$(realpath "$1"); pkg=$(realpath "$2"); mkdir -p "$3"; out=$(realpath "$3")

mib() { echo $(( ($1 + 1048575) / 1048576 )); }
base=$(mib "$(zstd -dc "$archive" | wc -c)")
packed=$(mib "$(stat -c %s "$archive")")
modules=$(mib "$(zstd -dc "$pkg"/modules-*.tar.zst | wc -c)")
# EFI partition + installed stick system + the two payload copies + room for ext4 and temporary files
size=$(( 512 + base + packed + 2 * modules + 1024 ))
size=$(( (size + 255) / 256 * 256 ))
echo "image size: $size MiB (base $base, packed base $packed, modules $modules)"
[ "$size" -le 7168 ] || { echo "the image no longer fits an 8 GB stick" >&2; exit 1; }

img=$out/xlinos-installer.img
ids=$(mktemp)
trap 'rm -f "$ids"' EXIT
rm -f "$img"
truncate -s "${size}M" "$img"
python3 "$here/installer/xlin-install-disk" --target "$img" --confirm-name "$img" --ids-out "$ids"
python3 "$here/installer/xlin-install-system" --target "$img" --ids "$ids" --rootfs "$archive" --kernel-pkg "$pkg" \
  --hostname xlinos-installer --media
zstd -T0 -10 -q -f "$img" -o "$img.zst"
( cd "$out" && sha256sum xlinos-installer.img.zst >xlinos-installer.img.zst.sha256 )
ls -l "$out"
echo "USB IMAGE COMPLETE"
