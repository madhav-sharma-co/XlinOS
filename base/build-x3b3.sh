#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# XlinOS base, step X3b-3: turn the X3b-2 result into a bootable raw disk image with the pinned Xlin kernel.
#   LFS=/dir/with/the/X3b-2/result  KERNEL_PKG=/dir/of/the/verified/xlin/package  OUT=/out/dir  base/build-x3b3.sh
# Run as a normal user with sudo. Produces $OUT/xlinos-x3b3-root.img (ext4, no partition table). The kernel is
# not inside it: the launcher (xlin-run from the kernel package) passes the kernel to QEMU, as the kernel
# documentation describes. A boot loader and a partitioned disk are not part of this step (build-x3c.sh calls
# this script with ROOT_SPEC, EXTRA_FSTAB, ROOT_FS_UUID, IMG_SIZE and IMG_NAME set to make the disk).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${LFS:?LFS must be set}"; : "${KERNEL_PKG:?KERNEL_PKG must be set}"; : "${OUT:?OUT must be set}"
[ "$(id -u)" != 0 ] || { echo "run as a normal user with sudo, not as root" >&2; exit 1; }
grep -q '^x3b2=complete' "$LFS/.xlinos-x3b/BUILD-INFO" 2>/dev/null || { echo "X3b-2 result not found in $LFS" >&2; exit 1; }
# shellcheck source=scripts/chroot-host.sh
. "$here/scripts/chroot-host.sh"

rel=$(sed -n 's/^xlin_kernel_release=//p' "$KERNEL_PKG/SOURCE-PIN.txt")
[ "$rel" = 6.18.64-xlin ] || { echo "unexpected kernel release '$rel' (the self-test expects 6.18.64-xlin)" >&2; exit 1; }
ROOT_SPEC=${ROOT_SPEC:-/dev/vda}; IMG_SIZE=${IMG_SIZE:-4G}; IMG_NAME=${IMG_NAME:-xlinos-x3b3-root.img}
mkdir -p "$OUT"; OUT=$(realpath "$OUT")
W=$(mktemp -d)

echo "== kernel modules and boot files for $rel"
mkdir -p "$W/mods"; tar --zstd -xf "$KERNEL_PKG/modules-$rel.tar.zst" -C "$W/mods"
src=$(find "$W/mods" -type d -path "*/modules/$rel" | head -n1); [ -n "$src" ] || { echo "no modules/$rel in the modules tarball" >&2; exit 1; }
sudo install -d "$LFS/usr/lib/modules" "$LFS/boot"
sudo rm -rf "$LFS/usr/lib/modules/$rel"
sudo cp -a "$src" "$LFS/usr/lib/modules/"
sudo install -m644 "$KERNEL_PKG/vmlinuz-xlin-$rel" "$LFS/boot/vmlinuz-xlin-$rel"
sudo install -m644 "$KERNEL_PKG/config-$rel" "$KERNEL_PKG/System.map-$rel" "$LFS/boot/"

echo "== system configuration (LFS chapter 9 and 10.2, systemd edition, reduced)"
sudo tee "$LFS/etc/hostname" >/dev/null <<<'xlinos'
sudo tee "$LFS/etc/hosts" >/dev/null <<'EOT'
127.0.0.1 localhost xlinos
::1       localhost ip6-localhost ip6-loopback
EOT
sudo tee "$LFS/etc/fstab" >/dev/null <<'EOT'
# <file system> <mount point> <type> <options> <dump> <fsck>
$ROOT_SPEC        /             ext4   defaults  0      1
EOT
if [ -n "${EXTRA_FSTAB:-}" ]; then printf '%s\n' "$EXTRA_FSTAB" | sudo tee -a "$LFS/etc/fstab" >/dev/null; fi
sudo install -d "$LFS/boot/efi"
sudo tee "$LFS/usr/lib/os-release" >/dev/null <<EOT
NAME="XlinOS"
PRETTY_NAME="XlinOS (source-built base, X3b-3 test image, Xlin $rel)"
ID=xlinos
BUILD_ID=x3b3-test
HOME_URL="https://github.com/madhav-sharma-co/XlinOS"
EOT
sudo ln -sf ../usr/lib/os-release "$LFS/etc/os-release"
sudo tee "$LFS/etc/shells" >/dev/null <<'EOT'
/bin/sh
/bin/bash
EOT
sudo install -d "$LFS/etc/systemd/network"
sudo tee "$LFS/etc/systemd/network/10-dhcp.network" >/dev/null <<'EOT'
[Match]
Name=en* eth*

[Network]
DHCP=yes
EOT
sudo ln -sf ../run/systemd/resolve/stub-resolv.conf "$LFS/etc/resolv.conf"
# The self-test (a CI aid): its unit does nothing unless "xlinos.selftest" is on the kernel command line.
sudo install -d "$LFS/usr/lib/xlinos"
sudo install -m755 "$here/image/x3b3-selftest.sh" "$LFS/usr/lib/xlinos/x3b3-selftest.sh"
sudo install -m644 "$here/image/u8-glibc-kernel-test.c" "$LFS/usr/lib/xlinos/u8-glibc-kernel-test.c"
sudo install -m644 "$here/image/xlinos-x3b3-selftest.service" "$LFS/usr/lib/systemd/system/xlinos-x3b3-selftest.service"

echo "== depmod and unit enabling in the chroot"
install_chroot_scripts "$here"
trap 'umount_kernfs; sudo rm -rf "$LFS/xlinos-base"; rm -rf "$W"' EXIT
mount_kernfs
sudo chroot "$LFS" /usr/bin/env -i HOME=/root TERM=dumb PATH=/usr/bin:/usr/sbin /bin/bash -euc "
  depmod -a $rel
  systemctl enable systemd-networkd.service systemd-resolved.service xlinos-x3b3-selftest.service
  : > /etc/machine-id
  rm -rf /tmp/* /var/tmp/*"
umount_kernfs
sudo rm -rf "$LFS/xlinos-base"

echo "== ext4 image"
img="$OUT/$IMG_NAME"
rm -f "$img"
# no virtual file systems may be mounted and nothing from the build may be inside the tree
mountpoint -q "$LFS/proc" && { echo "$LFS/proc is still mounted" >&2; exit 1; }
sudo rm -rf "$LFS/sources" "$LFS/build" "$LFS/xlinos-base"
sudo mke2fs -q -t ext4 -L xlinos-root ${ROOT_FS_UUID:+-U "$ROOT_FS_UUID"} -d "$LFS" "$img" "$IMG_SIZE"
sudo chown "$(id -u):$(id -g)" "$img"
e2fsck -fn "$img"
ls -l "$img"; du -h "$img"
echo "image: $img (kernel $rel)"
