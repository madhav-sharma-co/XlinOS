#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Compiles and installs xpm and what it needs for signed packages (step X4j). Runs inside the build chroot:
#   x4j-compile.sh SRC PREFIX SYSCONFDIR LOCALSTATEDIR
# SRC holds one unpacked source tree per name below. build-x4j.sh fetches and verifies them.
set -euo pipefail
src=$1 prefix=$2 etc=$3 var=$4

build() {  # build NAME [configure options]
  local name=$1; shift
  cd "$src/$name"
  ./configure --prefix="$prefix" --sysconfdir="$etc" --localstatedir="$var" --libdir="$prefix/lib" "$@"
  make
  make install
}

build libgpg-error --disable-static --disable-tests --disable-doc
build libgcrypt --disable-static --disable-doc
build libassuan --disable-static --disable-doc
build libksba --disable-static
build npth --disable-static
# GnuPG only verifies and manages package keys here: no LDAP, smart cards or documentation
build gnupg --disable-ldap --disable-scdaemon --disable-doc
build gpgme --disable-static --disable-gpg-test --disable-gpgsm-test --disable-gpgconf-test --disable-g13-test
build libarchive --disable-static
# the fakeroot archive has no generated configure script
(cd "$src/fakeroot" && autoreconf -fi)
build fakeroot --libdir="$prefix/lib/libfakeroot" --disable-static --with-ipc=sysv

# xpm, the Xlin package manager (pacman 7.1.0 renamed, GPL-2.0-or-later), from the commit in pins/xpm.env
cd "$src/xpm"
meson setup build --prefix="$prefix" --libdir=lib --sysconfdir="$etc" --localstatedir="$var" \
  --buildtype=release -Ddoc=disabled -Dscriptlet-shell=/usr/bin/bash -Dldconfig=/usr/sbin/ldconfig
ninja -C build
ninja -C build install
install -Dm644 COPYING "$prefix/share/licenses/xpm/COPYING"
install -Dm644 NOTICE "$prefix/share/licenses/xpm/NOTICE"
