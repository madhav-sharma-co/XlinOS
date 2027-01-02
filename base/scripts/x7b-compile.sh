#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# The LLVM to SPIR-V translator and Mesa (step X7b). Runs inside the build chroot:  x7b-compile.sh SRC
# (SRC/NAME holds the unpacked source of NAME)
# AMD and NVIDIA drivers and Vulkan are not part of this step.
set -euo pipefail
cmake -G Ninja -S "$1/spirv-llvm-translator" -B "$1/spirv-llvm-translator/build" -DCMAKE_INSTALL_PREFIX=/usr \
  -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_BUILD_TYPE=Release -DCMAKE_SKIP_INSTALL_RPATH=ON -DBUILD_SHARED_LIBS=ON \
  -DLLVM_EXTERNAL_SPIRV_HEADERS_SOURCE_DIR=/usr -DLLVM_INCLUDE_TESTS=OFF
ninja -C "$1/spirv-llvm-translator/build"
ninja -C "$1/spirv-llvm-translator/build" install
install -Dm644 "$1/spirv-llvm-translator/LICENSE.TXT" /usr/share/licenses/spirv-llvm-translator/LICENSE.TXT
ldconfig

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
