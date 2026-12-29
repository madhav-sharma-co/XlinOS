#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# XlinOS base, step X4h: everyday tools. Builds lspci and setpci (pciutils), lsusb (usbutils, with libusb), the PCI
# and USB name lists (hwdata), the nano editor, git and the OpenSSH CLIENT in the chroot. The SSH server is deliberately not installed:
# letting others log in over the network is a separate decision. Run on top of the X4g result:
#   LFS=/dir/with/the/X4g/result  base/build-x4h.sh        (normal user with sudo)
# The sources are the unchanged upstream archives from Ubuntu's package archive, downloaded over HTTPS and checked
# against the SHA-256 of the files that matched Ubuntu's signed index.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${LFS:?LFS must be set}"
[ "$(id -u)" != 0 ] || { echo "run as a normal user with sudo, not as root" >&2; exit 1; }
grep -q '^x4g=complete' "$LFS/.xlinos-x3b/BUILD-INFO" 2>/dev/null || { echo "X4g result not found in $LFS" >&2; exit 1; }
# shellcheck source=base/scripts/chroot-host.sh
source "$here/scripts/chroot-host.sh"

pool=https://archive.ubuntu.com/ubuntu/pool/main
tmp=$(mktemp -d)
trap 'umount_kernfs; sudo rm -rf "$LFS/build/x4h"; rm -rf "$tmp"' EXIT
get() {  # get NAME SHA256 PATH: download, check, unpack into $LFS/build/x4h/NAME
  local file=$tmp/${3##*/}
  curl --fail --location --proto '=https' --retry 4 --retry-all-errors -o "$file" "$pool/$3"
  echo "$2  $file" | sha256sum -c -
  sudo install -d "$LFS/build/x4h/$1"
  sudo tar -xf "$file" -C "$LFS/build/x4h/$1" --strip-components=1 --no-same-owner
}
get hwdata 0b0508d1f17014aeb216f1cab9216f1377fd7c211ac94e0498c234e1e4a468d5 h/hwdata/hwdata_0.411.orig.tar.gz
get pciutils a42e6e3f76fb6b1f6ac2e08cdd151f6bf78bc4f6312c591f4b6ec197582ede3a p/pciutils/pciutils_3.15.0.orig.tar.gz
get libusb fea36f34f9156400209595e300840767ab1a385ede1dc7ee893015aea9c6dbaf libu/libusb-1.0/libusb-1.0_1.0.30.orig.tar.bz2
get usbutils 659f40c440e31ba865c52c818a33d3ba6a97349e3353f8b1985179cb2aa71ec5 u/usbutils/usbutils_019.orig.tar.xz
get nano 05ecb99247b782e8a5b3a25ed4101dd034b0236902f7449bc9795b717642f7e9 n/nano/nano_9.2.orig.tar.xz
get git 457fdb04dc8728e007d4688695e6912e6f680727920f2a40bf11eacc17505357 g/git/git_2.55.0.orig.tar.xz
get openssh 9643e644c20dfef1271eaccc488ae4cebc9b5352b800c30771233880d985c74c o/openssh/openssh_10.5p1.orig.tar.xz

mount_kernfs
run_in_chroot -euc 'cd /build/x4h/hwdata
  ./configure --prefix=/usr --disable-blacklist
  make install'
# pciutils must not install its own copy of pci.ids, nor update-pciids (it downloads at run time)
run_in_chroot -euc 'cd /build/x4h/pciutils
  sed -r "/INSTALL/{/PCI_IDS|update-pciids /d; s/update-pciids.8//}" -i Makefile
  make PREFIX=/usr SHAREDIR=/usr/share/hwdata SHARED=yes
  make PREFIX=/usr SHAREDIR=/usr/share/hwdata SHARED=yes install install-lib
  chmod 755 /usr/lib/libpci.so.*'
run_in_chroot -euc 'cd /build/x4h/libusb
  ./configure --prefix=/usr --disable-static CFLAGS=-O2
  make
  make install'
# lsusb takes its names from udev'\''s hardware database, so make sure that database exists
run_in_chroot -euc 'cd /build/x4h/usbutils
  meson setup build --prefix=/usr --buildtype=release
  ninja -C build
  ninja -C build install
  systemd-hwdb update --usr'
run_in_chroot -euc 'cd /build/x4h/nano
  ./configure --prefix=/usr --sysconfdir=/etc --enable-utf8 --docdir=/usr/share/doc/nano
  make
  make install'
# no Rust compiler in the base; symlinks instead of many hard links
# shellcheck disable=SC2016  # variables are for the shell in the chroot
run_in_chroot -euc 'cd /build/x4h/git
  opts="prefix=/usr CFLAGS=-O2 NO_RUST=1 NO_TCLTK=1 NO_PYTHON=1 INSTALL_SYMLINKS=1"
  make $opts
  make $opts install
  test -x /usr/libexec/git-core/git-remote-https'
# only the client programs are copied out of a staging install
# shellcheck disable=SC2016  # variables are for the shell in the chroot
run_in_chroot -euc 'cd /build/x4h/openssh
  ./configure --prefix=/usr --sysconfdir=/etc/ssh --libexecdir=/usr/lib/ssh --with-default-path=/usr/bin
  make
  make DESTDIR=/build/x4h/ssh-root install-files install-sysconf
  cd /build/x4h/ssh-root
  install -d -m 755 /usr/bin /usr/lib/ssh /etc/ssh /usr/share/man/man1 /usr/share/man/man5
  for p in ssh scp sftp ssh-add ssh-agent ssh-keygen ssh-keyscan; do
    install -m 755 "usr/bin/$p" /usr/bin/
    install -m 644 "usr/share/man/man1/$p.1" /usr/share/man/man1/
  done
  install -m 755 usr/lib/ssh/ssh-pkcs11-helper /usr/lib/ssh/
  install -m 644 etc/ssh/ssh_config /etc/ssh/
  install -m 644 usr/share/man/man5/ssh_config.5 /usr/share/man/man5/
  install -Dm644 ../openssh/LICENCE /usr/share/doc/openssh/LICENCE'
run_in_chroot -euc 'lspci --version
  lsusb --version
  nano --version
  git --version
  ssh -V
  ! command -v sshd'
echo "x4h=complete" | sudo tee -a "$LFS/.xlinos-x3b/BUILD-INFO" >/dev/null
echo "X4H COMPLETE"
