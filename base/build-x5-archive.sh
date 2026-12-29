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
# The archive carries owners and permissions into the installed system. A build tree can hold paths that everyone
# may write (CI builds under a directory whose default access list overrides the umask), and its top directory belongs
# to whoever unpacked the previous step. Neither may reach a system anyone uses: take that write permission away,
# which gives the same modes a umask of 022 would have given, and check the result.
tree() {  # tree FIND-ARGUMENTS...: the files and directories that go into the archive
  sudo find "$LFS" -xdev \( -path "$LFS/sources" -o -path "$LFS/build" -o -path "$LFS/xlinos-base" \
    -o -path "$LFS/tmp" -o -path "$LFS/var/tmp" \) -prune -o \( -type f -o -type d \) "$@"
}
echo "writable by everyone before the fix: $(tree -perm -0002 ! -perm -1000 -print | wc -l)"
sudo chown 0:0 "$LFS"
tree -perm -0002 ! -perm -1000 -exec chmod go-w {} +
tree -gid 0 -perm -0020 ! -perm -1000 -exec chmod g-w {} +
left=$(tree \( -perm -0002 -o \( -gid 0 -perm -0020 \) \) ! -perm -1000 -print)
[ -z "$left" ] || { echo "still writable by others than their owner:"; echo "$left" | head -20; exit 1; } >&2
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
