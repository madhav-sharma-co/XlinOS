#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# XlinOS base, step X6a: the first part of the desktop, the libraries for the screen, the keyboard and the mouse
# (Wayland, libinput, xkbcommon, wlroots). Run on top of the X4j result:
#   LFS=/dir/with/the/X4j/result  base/build-x6a.sh        (normal user with sudo)
# The libraries are the unchanged upstream archives from Ubuntu's package archive, checked against the checksum
# of the files that matched Ubuntu's signed index.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${LFS:?LFS must be set}"
[ "$(id -u)" != 0 ] || { echo "run as a normal user with sudo, not as root" >&2; exit 1; }
grep -q '^x4a=complete' "$LFS/.xlinos-x3b/BUILD-INFO" 2>/dev/null || { echo "X4a result not found in $LFS" >&2; exit 1; }
# shellcheck source=base/scripts/chroot-host.sh
source "$here/scripts/chroot-host.sh"

pool=https://archive.ubuntu.com/ubuntu/pool
tmp=$(mktemp -d)
trap 'umount_kernfs; sudo rm -rf "$LFS/build/x6a"; rm -rf "$tmp"' EXIT
get() {  # get NAME SHA512-or-SHA256 PATH: download, check, unpack into $LFS/build/x6a/NAME
  local file=$tmp/${3##*/}
  curl --fail --location --proto '=https' --retry 4 --retry-all-errors -o "$file" "$pool/$3"
  if [ "${#2}" = 128 ]; then echo "$2  $file" | sha512sum -c -; else echo "$2  $file" | sha256sum -c -; fi
  sudo install -d "$LFS/build/x6a/$1"
  sudo tar -xf "$file" -C "$LFS/build/x6a/$1" --strip-components=1 --no-same-owner
}
# The hardware name lists come with X4h. A graphics build (X7) runs this step straight after X4a, without them.
with_hwdata=
if ! sudo test -e "$LFS/usr/share/pkgconfig/hwdata.pc"; then
  with_hwdata=1
  get hwdata 0b0508d1f17014aeb216f1cab9216f1377fd7c211ac94e0498c234e1e4a468d5 main/h/hwdata/hwdata_0.411.orig.tar.gz
fi
get wayland 50861b0c40cedec5f31b49ff1e99fc135a299fa4a8e2ff50ff4bac3f42e2f3f7be38271929fd2f6e58d83d5df516f643946ceba7937cc199581487c082c7ec31 main/w/wayland/wayland_1.26.0.orig.tar.xz
get wayland-protocols c6f58586c4e3046fb545f31959eb662426ddf94cab627a136bec905c3a1c75087ed2850d49e44964241a9158a3559ad02607647a19fb5f1c1fb254160b04806c main/w/wayland-protocols/wayland-protocols_1.49.orig.tar.xz
get libdisplay-info a8ff3a916d82c928dec5e01a1f4026001043b84c4943c6fedfa32f7d5a028b5e8371e84ed8b8132c304af4101583c287b16d58471d22a52fdb9c1284f4fb01f7 main/libd/libdisplay-info/libdisplay-info_0.3.0.orig.tar.bz2
get libdrm ef2abddea59d1e93c83a48de920431b839ab50d6071ef4da3cf126e7d64ba7b235f2e34e1169d49ad9de2937a0a18acd66bb8d324b067239b1136e0ddbe792a1 main/libd/libdrm/libdrm_2.4.134.orig.tar.xz
get pixman 10ddb88b51f5456c440d77a7b4230600b099e818378a9b55f715bbe5ec3d9f1e9da2124d28a2bd3377f1ab20af87e0ec4fa9dadaa20a2f1f880dd2dc7f27ca6c main/p/pixman/pixman_0.46.4.orig.tar.gz
get xkeyboard-config 2c24f9cca97b8863ff2e71fc3780e9c3e22e4486c80d45022e2208d559bdb40824bdb8a4037e0d5690900b6e080ddef4eacfc8bff843e04ba5ab86940f1fb6ea main/x/xkeyboard-config/xkeyboard-config_2.48.orig.tar.xz
get libxkbcommon f9914c8abacc879b20477f5bcf9182af45c01c4e9ec55d93e7ab62de85ef89cb0ae8b75425638270ddce0270c87d388e7014f2d25299616abd614f437d894d4b main/libx/libxkbcommon/libxkbcommon_1.13.1.orig.tar.gz
get libevdev df921b429ce898765a3cbfc1462d3d2bbb1c809cedd096313c54e9aa034e685ebd9589e2fc6e5aed1ae9f48554feabc703cbbfcfeefaa3b502d7859602f2af5d main/libe/libevdev/libevdev_1.13.6+dfsg.orig.tar.xz
get mtdev b2dab6616c6d18efab8294a8b71d38b82a9af97cb73d966b01db4c01776aa6f38b68225e15c3441267b21bc6299cf339ececca9a2a49f062f5eebd9d2bfebf6c main/m/mtdev/mtdev_1.1.7.orig.tar.gz
get libinput 0b3120444bce4b7c509150f49a75aa9457f0d6faad2a322cfee30bbff2442e1329de0d0b63c8f29ed008b7a591bd3c0f7fb8c705f88fa8712ec93eff6a0c6b06 main/libi/libinput/libinput_1.31.3.orig.tar.gz
get seatd 302564d54d8e28191fadfd734f2675ecb0c9e0615a58011b89ef15dfa4dbaa96 universe/s/seatd/seatd_0.9.3.orig.tar.gz
get wlroots 0103d558b0cbcaaa527778f827da73a5baa1061c21de7b693766101703d07fc58dcafdc12df8860dc33502b8db8ae795d773b2e925111a4bc500c939f9b1fbff universe/w/wlroots/wlroots_0.20.2.orig.tar.bz2

sudo install -m755 "$here/scripts/x6a-compile.sh" "$LFS/build/x6a/compile.sh"
sudo install -m755 "$here/scripts/test-x6a.sh" "$LFS/build/x6a/test.sh"
mount_kernfs
if [ -n "$with_hwdata" ]; then
  run_in_chroot -euc 'cd /build/x6a/hwdata
    ./configure --prefix=/usr --disable-blacklist
    make install'
fi
run_in_chroot /build/x6a/compile.sh /build/x6a /usr /etc /var
run_in_chroot -euc 'ldconfig
  /build/x6a/test.sh /build/x6a/wlroots/tinywl/tinywl.c'
echo "x6a=complete" | sudo tee -a "$LFS/.xlinos-x3b/BUILD-INFO" >/dev/null
echo "X6A COMPLETE"
