#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# TEST DISKS ONLY. Puts a throwaway package repository on an installed XlinOS disk image and trusts its key, so
# that the boot test can install and remove a package as a user would. Never run it on a disk that is shipped or
# used: whoever made the key can sign packages that the system then accepts.
#   base/scripts/add-test-repo.sh DISK_IMAGE IDS_JSON      (normal user with sudo)
set -euo pipefail
image=${1:?disk image} ids=${2:?ids.json of that disk}
here=$(cd "$(dirname "$0")" && pwd)
[ -f "$image" ] || { echo "$image is not an image file" >&2; exit 1; }
offset=$(python3 -I -c 'import json, sys; print(int(json.load(open(sys.argv[1]))["root_offset"]))' "$ids")
LFS=$(mktemp -d /tmp/xlinos-testdisk.XXXXXX)
# shellcheck source=base/scripts/chroot-host.sh
source "$here/chroot-host.sh"
cleanup() {
  umount_kernfs
  sudo umount "$LFS"
  rmdir "$LFS"
}
sudo mount -o "loop,offset=$offset" "$image" "$LFS"
trap cleanup EXIT
mount_kernfs
sudo install -m755 "$here/in-chroot-test-repo.sh" "$LFS/tmp/in-chroot-test-repo.sh"
sudo touch "$LFS/tmp/xlinos-test-disk"
run_in_chroot /tmp/in-chroot-test-repo.sh
sudo rm -f "$LFS/tmp/in-chroot-test-repo.sh" "$LFS/tmp/xlinos-test-disk"
