#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Test of xlin-install-disk on a sparse image file. Needs python3, fdisk (sfdisk), gdisk (for the checks), dosfstools, e2fsprogs, util-linux, run as root.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tool=$here/xlin-install-disk
w=$(mktemp -d); trap 'rm -rf "$w"' EXIT
fail=0
ok()  { echo "XLINOS-INSTALLER: PASS $*"; }
bad() { echo "XLINOS-INSTALLER: FAIL $*"; fail=$((fail + 1)); }
chk() { local what=$1; shift; if "$@"; then ok "$what"; else bad "$what"; fi; }
j() { python3 -c "import json,sys;print(json.load(open(sys.argv[1]))[sys.argv[2]])" "$@"; }

truncate -s 3G "$w/a.img"
# a marker that must survive every refused or plan-only run
printf 'DATA' | dd of="$w/a.img" bs=1 seek=100 conv=notrunc status=none
sum0=$(sha256sum "$w/a.img" | cut -d' ' -f1)

"$tool" --target "$w/a.img" --plan >/dev/null
chk "plan only changes nothing" test "$(sha256sum "$w/a.img" | cut -d' ' -f1)" = "$sum0"
"$tool" --target "$w/a.img" --confirm-name wrong >/dev/null 2>&1; rc=$?
chk "wrong confirmation name refused (exit 2)" test $rc = 2
chk "wrong confirmation name changes nothing" test "$(sha256sum "$w/a.img" | cut -d' ' -f1)" = "$sum0"
echo wrong | "$tool" --target "$w/a.img" >/dev/null 2>&1; rc=$?
chk "wrong typed name refused (exit 2)" test $rc = 2
"$tool" --target "$w" --confirm-name "$w" >/dev/null 2>&1; rc=$?
chk "directory refused" test $rc = 2
"$tool" --target "$w/missing" --confirm-name "$w/missing" >/dev/null 2>&1; rc=$?
chk "missing target refused" test $rc = 2
truncate -s 1G "$w/small.img"
"$tool" --target "$w/small.img" --confirm-name "$w/small.img" >/dev/null 2>&1; rc=$?
chk "target under 2 GiB refused" test $rc = 2

"$tool" --target "$w/a.img" --confirm-name "$w/a.img" --ids-out "$w/a.json" >/dev/null; rc=$?
chk "install on the image succeeds" test $rc = 0
eo=$(j "$w/a.json" esp_offset); ro=$(j "$w/a.json" root_offset)
chk "GPT has 2 partitions" test "$(sgdisk -p "$w/a.img" | grep -cE '^ +[12] ')" = 2
chk "partition 1 is EFI (ef00)" bash -c "sgdisk -i 1 '$w/a.img' | grep -q 'EFI system'"
chk "ESP PARTUUID as recorded" bash -c "sgdisk -i 1 '$w/a.img' | grep -qi '$(j "$w/a.json" esp_partuuid)'"
chk "root PARTUUID as recorded" bash -c "sgdisk -i 2 '$w/a.img' | grep -qi '$(j "$w/a.json" root_partuuid)'"
chk "ESP is vfat with the recorded id" bash -c "blkid -o export -p -O $eo '$w/a.img' | grep -qx 'TYPE=vfat' && blkid -o export -p -O $eo '$w/a.img' | grep -qx 'UUID=$(j "$w/a.json" esp_uuid)'"
chk "root is ext4 with the recorded UUID" bash -c "blkid -o export -p -O $ro '$w/a.img' | grep -qx 'TYPE=ext4' && blkid -o export -p -O $ro '$w/a.img' | grep -qx 'UUID=$(j "$w/a.json" root_fs_uuid)'"
chk "ext4 passes fsck" fsck.ext4 -n -f "$w/a.img?offset=$ro"
chk "old data is gone" bash -c "! dd if='$w/a.img' bs=1 skip=100 count=4 status=none | grep -q DATA"

cp "$w/a.img" "$w/b.img"
"$tool" --target "$w/b.img" --confirm-name "$w/b.img" --ids-out "$w/b.json" >/dev/null
for k in esp_partuuid root_partuuid root_fs_uuid esp_uuid; do
  chk "second install has a different $k" test "$(j "$w/a.json" $k)" != "$(j "$w/b.json" $k)"
done
echo "XLINOS-INSTALLER: DONE failures=$fail"
exit $((fail > 0))
