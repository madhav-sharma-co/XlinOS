#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Mesa (step X7b). Runs inside the build chroot:  x7b-compile.sh SRC   (SRC/mesa holds the unpacked source)
# AMD and NVIDIA drivers and Vulkan are not part of this step.
set -euo pipefail
cd "$1/mesa"
meson setup build --prefix=/usr --libdir=lib --sysconfdir=/etc --buildtype=release --wrap-mode=nodownload \
  -D platforms=x11,wayland -D gallium-drivers=iris,virgl,llvmpipe -D vulkan-drivers= -D glx=dri -D egl=enabled \
  -D gbm=enabled -D gles2=enabled -D llvm=enabled -D shared-llvm=enabled -D valgrind=disabled -D libunwind=disabled \
  -D glvnd=disabled -D gallium-va=disabled
ninja -C build
ninja -C build install
install -d /usr/share/licenses/mesa
cp -r licenses/. /usr/share/licenses/mesa/
install -m644 docs/license.rst /usr/share/licenses/mesa/
ldconfig
echo "X7B: Mesa installed"
