#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# XlinOS base, step X3c: a bootable GPT disk image (EFI system partition with GRUB + ext4 root partition).
#   LFS=/dir/with/the/X3b-2/result  KERNEL_PKG=/dir/of/the/verified/xlin/package  OUT=/out/dir  base/build-x3c.sh
# Run as a normal user with sudo; needs gdisk (sgdisk), dosfstools, mtools, e2fsprogs. Produces $OUT/xlinos-x3c-disk.img.
# The boot loader is the GRUB built in X3b-2 (x86_64-efi), made into one standalone EFI program with
# grub-mkstandalone and placed at the removable-media path EFI/BOOT/BOOTX64.EFI. No firmware boot entry is created
# and no Secure Boot is used. Partitions and file systems get fixed identifiers so that the boot configuration can
# name them; they are the same for every build and are not secrets.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${LFS:?LFS must be set}"; : "${KERNEL_PKG:?KERNEL_PKG must be set}"; : "${OUT:?OUT must be set}"
# shellcheck source=scripts/chroot-host.sh
. "$here/scripts/chroot-host.sh"
for t in sgdisk mkfs.fat mcopy mmd; do command -v "$t" >/dev/null || { echo "missing tool: $t" >&2; exit 1; }; done

ROOT_PARTUUID=5d1f2a3c-0b7e-4c59-9a11-6f3b8e2d4a01
ESP_PARTUUID=5d1f2a3c-0b7e-4c59-9a11-6f3b8e2d4a02
ROOT_FS_UUID=7a1c0e54-93b2-4d6a-8f3e-1b2c3d4e5f60
ESP_VOLID=12345678          # FAT volume id; GRUB shows it as 1234-5678
ESP_UUID=1234-5678
ESP_MIB=128
rel=$(sed -n 's/^xlin_kernel_release=//p' "$KERNEL_PKG/SOURCE-PIN.txt")
mkdir -p "$OUT"; OUT=$(realpath "$OUT")

echo "== root file system image (ext4) with the kernel modules, configuration and self-test"
ROOT_SPEC="PARTUUID=$ROOT_PARTUUID" \
EXTRA_FSTAB="PARTUUID=$ESP_PARTUUID  /boot/efi  vfat   umask=0077,nofail  0  0" \
ROOT_FS_UUID=$ROOT_FS_UUID IMG_SIZE=${IMG_SIZE:-4G} IMG_NAME=xlinos-x3c-root.img \
  bash "$here/build-x3b3.sh"
root_img="$OUT/xlinos-x3c-root.img"

echo "== GRUB (standalone EFI program built in the chroot)"
sudo tee "$LFS/tmp/grub.cfg" >/dev/null <<EOT
serial --unit=0 --speed=115200
terminal_input console serial
terminal_output console serial
set timeout=1
set default=0
search --no-floppy --fs-uuid --set=esp $ESP_UUID
search --no-floppy --fs-uuid --set=root $ROOT_FS_UUID
set extra=""
if [ -f (\$esp)/xlinos.selftest ]; then set extra="xlinos.selftest"; fi
menuentry "XlinOS (Xlin $rel)" {
  linux /boot/vmlinuz-xlin-$rel root=PARTUUID=$ROOT_PARTUUID rw rootfstype=ext4 init=/usr/lib/systemd/systemd console=tty0 console=ttyS0,115200 panic=-1 module.sig_enforce=1 \$extra
}
EOT
trap 'umount_kernfs' EXIT
mount_kernfs
sudo chroot "$LFS" /usr/bin/env -i PATH=/usr/bin:/usr/sbin /bin/bash -euc '
  grub-mkstandalone -O x86_64-efi -o /tmp/BOOTX64.EFI \
    --modules="part_gpt fat ext2 search search_fs_uuid normal linux configfile test serial terminal echo" \
    "boot/grub/grub.cfg=/tmp/grub.cfg"
  ls -l /tmp/BOOTX64.EFI'
umount_kernfs
efi="$OUT/BOOTX64.EFI"
sudo cp "$LFS/tmp/BOOTX64.EFI" "$efi"; sudo chown "$(id -u):$(id -g)" "$efi"
sudo rm -f "$LFS/tmp/grub.cfg" "$LFS/tmp/BOOTX64.EFI"
file "$efi" | grep -q 'PE32+' || { echo "BOOTX64.EFI is not a PE32+ EFI program" >&2; exit 1; }

echo "== EFI system partition image (FAT32)"
esp_img="$OUT/xlinos-x3c-esp.img"
rm -f "$esp_img"; truncate -s ${ESP_MIB}M "$esp_img"
mkfs.fat -F 32 -n XLINOS_ESP -i $ESP_VOLID "$esp_img" >/dev/null
mmd -i "$esp_img" ::/EFI ::/EFI/BOOT
mcopy -i "$esp_img" "$efi" ::/EFI/BOOT/BOOTX64.EFI

echo "== GPT disk image"
disk="$OUT/xlinos-x3c-disk.img"
root_sectors=$(( $(stat -c %s "$root_img") / 512 ))
esp_start=2048; esp_sectors=$(( ESP_MIB * 2048 )); root_start=$(( esp_start + esp_sectors ))
total=$(( root_start + root_sectors + 2048 ))
rm -f "$disk"; truncate -s $(( total * 512 )) "$disk"
sgdisk -o "$disk" >/dev/null
sgdisk -n 1:$esp_start:$(( esp_start + esp_sectors - 1 )) -t 1:EF00 -c 1:"EFI system" -u 1:$ESP_PARTUUID "$disk" >/dev/null
sgdisk -n 2:$root_start:$(( root_start + root_sectors - 1 )) -t 2:8300 -c 2:xlinos-root -u 2:$ROOT_PARTUUID "$disk" >/dev/null
dd if="$esp_img" of="$disk" bs=512 seek=$esp_start conv=notrunc status=none
dd if="$root_img" of="$disk" bs=512 seek=$root_start conv=notrunc,sparse status=none
sgdisk -v "$disk"; sgdisk -p "$disk"
rm -f "$root_img" "$esp_img"
echo "disk image: $disk ($(du -h "$disk" | cut -f1) used of $(( total * 512 / 1048576 )) MiB), kernel $rel"
