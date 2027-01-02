#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# X11 client libraries, CMake, LLVM and Clang, and the SPIR-V tools (step X7a). Runs inside the build chroot:
#   x7a-compile.sh SRC     (SRC/NAME holds the unpacked source of NAME)
# The choices follow Beyond Linux From Scratch.
set -euo pipefail
src=$1
jobs=$(nproc)

keep_licences() {  # keep_licences NAME: the notices stay with what was built from them
  local file
  for file in "$src/$1"/COPYING* "$src/$1"/LICENSE* "$src/$1"/LICENCE* "$src/$1"/Copyright.txt; do
    if [ -f "$file" ]; then install -Dm644 "$file" "/usr/share/licenses/$1/${file##*/}"; fi
  done
}

for name in xorgproto libxau libxdmcp xcb-proto libxcb xtrans libx11 libxext libxfixes libice libsm libxt libxmu \
    libxrender libxrandr libxcursor libxi libxtst libxdamage libxcomposite libxinerama libxshmfence libxxf86vm \
    libxkbfile xcb-util xcb-util-image xcb-util-keysyms xcb-util-renderutil xcb-util-wm xcb-util-cursor; do
  echo "== X7A: $name"
  (cd "$src/$name" && ./configure --prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static \
     --docdir="/usr/share/doc/$name" >configure.out || { cat configure.out; exit 1; }
   make -j"$jobs" >make.out || { tail -n 60 make.out; exit 1; }
   make install >install.out || { tail -n 60 install.out; exit 1; })
  keep_licences "$name"
done
ldconfig

echo "== X7A: cmake"
(cd "$src/cmake"
 sed -i '/"lib64"/s/64//' Modules/GNUInstallDirs.cmake
 ./bootstrap --prefix=/usr --parallel="$jobs" --mandir=/share/man --docdir=/share/doc/cmake >bootstrap.out || { tail -n 60 bootstrap.out; exit 1; }
 make -j"$jobs" >make.out || { tail -n 60 make.out; exit 1; }
 make install >install.out)
keep_licences cmake

for name in mako pyyaml; do
  echo "== X7A: $name"
  (cd "$src/$name"
   pip3 wheel -q -w dist --no-cache-dir --no-build-isolation --no-deps "$PWD"
   pip3 install -q --no-index --no-deps dist/*.whl)
  keep_licences "$name"
done

cm() {  # cm NAME SOURCE-SUBDIR [cmake options]: configure, build and install with CMake and Ninja
  local name=$1 sub=$2; shift 2
  echo "== X7A: $name"
  cmake -G Ninja -S "$src/$name/$sub" -B "$src/$name/build" -DCMAKE_INSTALL_PREFIX=/usr \
    -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_BUILD_TYPE=Release -DCMAKE_SKIP_INSTALL_RPATH=ON "$@"
  ninja -C "$src/$name/build"
  ninja -C "$src/$name/build" install
}

# one shared LLVM library and one shared Clang library; code generation for this processor family only
cm llvm llvm -DLLVM_ENABLE_PROJECTS=clang -DLLVM_TARGETS_TO_BUILD=X86 -DLLVM_BUILD_LLVM_DYLIB=ON \
  -DLLVM_LINK_LLVM_DYLIB=ON -DCLANG_LINK_CLANG_DYLIB=ON -DLLVM_ENABLE_RTTI=ON -DLLVM_ENABLE_LIBXML2=OFF \
  -DLLVM_INCLUDE_TESTS=OFF -DLLVM_INCLUDE_BENCHMARKS=OFF -DLLVM_INCLUDE_EXAMPLES=OFF -DCLANG_INCLUDE_TESTS=OFF \
  -DCLANG_INCLUDE_DOCS=OFF -DCLANG_DEFAULT_PIE_ON_LINUX=ON -Wno-dev
for part in llvm clang; do
  install -Dm644 "$src/llvm/$part/LICENSE.TXT" "/usr/share/licenses/llvm/$part-LICENSE.TXT"
done
rm -rf "$src/llvm/build"

cm spirv-headers .
keep_licences spirv-headers
cm spirv-tools . -DSPIRV-Headers_SOURCE_DIR=/usr -DSPIRV_WERROR=OFF -DBUILD_SHARED_LIBS=ON \
  -DSPIRV_TOOLS_BUILD_STATIC=OFF -DSPIRV_SKIP_TESTS=ON
keep_licences spirv-tools
cm spirv-llvm-translator . -DBUILD_SHARED_LIBS=ON -DLLVM_EXTERNAL_SPIRV_HEADERS_SOURCE_DIR=/usr \
  -DLLVM_INCLUDE_TESTS=OFF
install -Dm644 "$src/spirv-llvm-translator/LICENSE.TXT" /usr/share/licenses/spirv-llvm-translator/LICENSE.TXT
ldconfig

clang --version
cmake --version
pkg-config --exists x11 xcb-dri3 xshmfence SPIRV-Tools LLVMSPIRVLib
echo "X7A: build tools installed"
