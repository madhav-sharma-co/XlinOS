# shellcheck shell=bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Host-side helpers for the chroot steps (LFS 7.3 "Preparing Virtual Kernel File Systems" and 7.4
# "Entering the Chroot Environment"). Source this file. Needs sudo. LFS must be set.

: "${LFS:?LFS must be set}"
case "$LFS" in /|"") echo "refusing to use '$LFS' as LFS" >&2; return 1 2>/dev/null || exit 1;; esac

mount_kernfs() {
  sudo mkdir -pv "$LFS"/{dev,proc,sys,run}
  mountpoint -q "$LFS/dev"     || sudo mount -v --bind /dev "$LFS/dev"
  mountpoint -q "$LFS/dev/pts" || sudo mount -vt devpts devpts -o gid=5,mode=0620 "$LFS/dev/pts"
  mountpoint -q "$LFS/proc"    || sudo mount -vt proc proc "$LFS/proc"
  mountpoint -q "$LFS/sys"     || sudo mount -vt sysfs sysfs "$LFS/sys"
  mountpoint -q "$LFS/run"     || sudo mount -vt tmpfs tmpfs "$LFS/run"
  if [ -h "$LFS/dev/shm" ]; then
    sudo install -v -d -m 1777 "$LFS$(realpath /dev/shm)"
  else
    mountpoint -q "$LFS/dev/shm" || sudo mount -vt tmpfs -o nosuid,nodev tmpfs "$LFS/dev/shm"
  fi
}

umount_kernfs() {
  mountpoint -q "$LFS/dev/shm" && sudo umount "$LFS/dev/shm"
  for m in dev/pts sys proc run dev; do
    mountpoint -q "$LFS/$m" && sudo umount "$LFS/$m"
  done
  return 0
}

# run_in_chroot SCRIPT_PATH_INSIDE_CHROOT [args...]
run_in_chroot() {
  sudo chroot "$LFS" /usr/bin/env -i \
    HOME=/root TERM=dumb \
    PATH=/usr/bin:/usr/sbin \
    MAKEFLAGS="-j$(nproc)" \
    /bin/bash "$@"
}

# install the build scripts into the tree (root-owned) and mark it as the build chroot
install_chroot_scripts() {
  local here=$1
  sudo rm -rf "$LFS/xlinos-base"
  sudo install -d -m 755 "$LFS/xlinos-base"
  sudo cp -r "$here/scripts" "$LFS/xlinos-base/scripts"
  sudo touch "$LFS/xlinos-base/.in-chroot"
}
