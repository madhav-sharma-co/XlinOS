#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Compiles and installs the libraries a Wayland desktop needs to use the screen, the keyboard and the mouse
# (step X6a). Runs inside the build chroot:
#   x6a-compile.sh SRC PREFIX SYSCONFDIR LOCALSTATEDIR
# SRC holds one unpacked source tree per name below. build-x6a.sh fetches and verifies them.
# Drawing is done by the processor (pixman); OpenGL (Mesa) and X11 programs are not part of this step.
set -euo pipefail
src=$1 prefix=$2 etc=$3 var=$4

keep_licences() {  # keep_licences NAME: the notices stay with what was built from them
  local file
  for file in "$src/$1"/COPYING* "$src/$1"/LICENSE* "$src/$1"/LICENCE*; do
    if [ -f "$file" ]; then install -Dm644 "$file" "$prefix/share/licenses/$1/${file##*/}"; fi
  done
}
build() {  # build NAME [meson options]
  local name=$1; shift
  meson setup "$src/$name/build" "$src/$name" --prefix="$prefix" --libdir=lib --sysconfdir="$etc" \
    --localstatedir="$var" --buildtype=release --wrap-mode=nodownload "$@"
  ninja -C "$src/$name/build"
  ninja -C "$src/$name/build" install
  keep_licences "$name"
}

build wayland -Ddocumentation=false -Dtests=false -Ddtd_validation=false
build wayland-protocols -Dtests=false
build libdisplay-info
build libdrm -Dintel=disabled -Dradeon=disabled -Damdgpu=disabled -Dnouveau=disabled -Dvmwgfx=disabled \
  -Dcairo-tests=disabled -Dman-pages=disabled -Dvalgrind=disabled -Dtests=false
build pixman -Dtests=disabled -Ddemos=disabled -Dlibpng=disabled -Dgtk=disabled
build xkeyboard-config -Dnls=false
build libxkbcommon -Denable-x11=false -Denable-wayland=false -Denable-xkbregistry=false -Denable-docs=false \
  -Denable-tools=false -Denable-bash-completion=false
build libevdev -Dtests=disabled -Ddocumentation=disabled -Dtools=disabled

(cd "$src/mtdev" && ./configure --prefix="$prefix" --libdir="$prefix/lib" --disable-static && make && make install)
keep_licences mtdev

build libinput -Dudev-dir="$prefix/lib/udev" -Dlibwacom=false -Ddebug-gui=false -Dtests=false \
  -Ddocumentation=false -Dlua-plugins=disabled -Dzshcompletiondir=no
build seatd -Dlibseat-logind=systemd -Dlibseat-seatd=disabled -Dlibseat-builtin=disabled -Dserver=disabled \
  -Dexamples=disabled -Dman-pages=disabled
build wlroots -Dxwayland=disabled -Dexamples=false -Drenderers= -Dallocators= -Dbackends=drm,libinput \
  -Dsession=enabled -Dlibliftoff=disabled -Dcolor-management=disabled -Dxcb-errors=disabled
