#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Pack the finished base (the X4c result) into the archive the installer unpacks:
#   LFS=/dir/with/the/X4c/result  OUT=/out/dir  base/build-x5-archive.sh   (normal user with sudo)
# Produces $OUT/xlinos-base.tar.zst. No kernel, no fstab for a particular disk, no accounts, no build leftovers.
set -euo pipefail
: "${LFS:?LFS must be set}"; : "${OUT:?OUT must be set}"
[ "$(id -u)" != 0 ] || { echo "run as a normal user with sudo, not as root" >&2; exit 1; }
grep -q '^x4d=complete' "$LFS/.xlinos-x3b/BUILD-INFO" 2>/dev/null || { echo "X4d result not found in $LFS" >&2; exit 1; }
for m in proc sys dev run; do ! mountpoint -q "$LFS/$m" || { echo "$LFS/$m is mounted" >&2; exit 1; }; done
mkdir -p "$OUT"; OUT=$(realpath "$OUT")
# The archive carries owners and permissions into the installed system. "/" of the build tree belongs to whoever
# unpacked the previous step, so without this the installed "/" would belong to an ordinary account number.
echo "directories not owned by root, or writable by group or others, before the fix:"
sudo find "$LFS" -xdev \( -path "$LFS/sources" -o -path "$LFS/build" -o -path "$LFS/xlinos-base" \) -prune -o \
  -type d \( ! -uid 0 -o -perm /022 \) -printf '  %U:%G %m /%P\n'
sudo chown 0:0 "$LFS" "$LFS/etc"
sudo chmod 755 "$LFS" "$LFS/etc"
for d in "" /etc /etc/pam.d /etc/systemd /usr /usr/bin /usr/lib /var; do
  [ "$(sudo stat -c %u:%a "$LFS$d")" = 0:755 ] || { echo "$d/ is not a root-only directory: $(sudo stat -c %u:%g:%a "$LFS$d")" >&2; exit 1; }
done
sudo tar -c -p --numeric-owner -C "$LFS" \
  --exclude=./sources --exclude=./build --exclude=./xlinos-base --exclude='./tmp/*' --exclude='./var/tmp/*' \
  --exclude=./etc/xlinos/recovery.hash --exclude=./etc/fstab --exclude=./etc/machine-id --exclude='./boot/*' . | zstd -T0 -q -o "$OUT/xlinos-base.tar.zst"
ls -l "$OUT/xlinos-base.tar.zst"
# grep must read the whole list: with -q it stops early, tar gets a write error and pipefail fails a good archive.
sudo tar --zstd -tf "$OUT/xlinos-base.tar.zst" | grep -x './usr/lib/xlin/xlin-firstboot' >/dev/null || { echo "archive is missing the first-boot setup" >&2; exit 1; }
echo "X5 ARCHIVE COMPLETE"
