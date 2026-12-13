# shellcheck shell=bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# LFS 13.1 (systemd) chapter 4 layout + chapter 5 "Compiling a Cross-Toolchain".
# Commands follow https://www.linuxfromscratch.org/lfs/view/13.1-systemd/ ; deviations are marked "XLINOS:".

stage_layout() {            # chapter 4.2 "Creating a Limited Directory Layout in the LFS Filesystem"
  mkdir -pv "$LFS"/{etc,var} "$LFS"/usr/{bin,lib,sbin} "$LFS"/usr/share
  for i in bin lib sbin; do
    ln -sfv "usr/$i" "$LFS/$i"
  done
  case $(uname -m) in
    x86_64) mkdir -pv "$LFS/lib64" ;;
  esac
  mkdir -pv "$LFS/tools"
}

stage_binutils_pass1() {    # 5.2
  unpack binutils-pass1 binutils-2.47.tar.xz
  mkdir -v build && cd build
  ../configure --prefix="$LFS/tools" \
               --with-sysroot="$LFS" \
               --target="$LFS_TGT"   \
               --disable-nls         \
               --enable-gprofng=no   \
               --disable-werror      \
               --enable-new-dtags    \
               --enable-default-hash-style=gnu
  make
  make install
}

stage_gcc_pass1() {         # 5.3
  unpack gcc-pass1 gcc-16.2.0.tar.xz
  unpack_into mpfr mpfr-4.2.2.tar.xz
  unpack_into gmp  gmp-6.3.0.tar.xz
  unpack_into mpc  mpc-1.4.1.tar.xz
  case $(uname -m) in
    x86_64) sed -e '/m64=/s/lib64/lib/' -i.orig gcc/config/i386/t-linux64 ;;
  esac
  mkdir -v build && cd build
  ../configure                  \
      --target="$LFS_TGT"       \
      --prefix="$LFS/tools"     \
      --with-glibc-version=2.44 \
      --with-sysroot="$LFS"     \
      --with-newlib             \
      --without-headers         \
      --enable-default-pie      \
      --enable-default-ssp      \
      --disable-fixincludes     \
      --disable-nls             \
      --disable-shared          \
      --disable-multilib        \
      --disable-threads         \
      --disable-libatomic       \
      --disable-libgomp         \
      --disable-libquadmath     \
      --disable-libssp          \
      --disable-libvtv          \
      --disable-libstdcxx       \
      --enable-languages=c,c++
  make
  make install
  cd ..
  cat gcc/limitx.h gcc/glimits.h gcc/limity.h > \
    "$("$LFS_TGT-gcc" -print-file-name=include)/limits.h"
}

stage_linux_headers() {     # 5.4  (LFS ships Linux 7.1.8; only its userspace API headers are used here)
  unpack linux-headers linux-7.1.8.tar.xz
  make mrproper
  make headers
  find usr/include -type f ! -name '*.h' -delete
  cp -rv usr/include "$LFS/usr"
}

stage_glibc() {             # 5.5
  unpack glibc glibc-2.44.tar.xz
  case $(uname -m) in
    x86_64)
      ln -sfv ../lib/ld-linux-x86-64.so.2 "$LFS/lib64"
      ln -sfv ../lib/ld-linux-x86-64.so.2 "$LFS/lib64/ld-lsb-x86-64.so.3"
      ;;
  esac
  patch -Np1 -i "$SRC/glibc-fhs-1.patch"
  patch -Np1 -i "$SRC/glibc-2.44-upstream_fixes-1.patch"
  mkdir -v build && cd build
  echo "rootsbindir=/usr/sbin" > configparms
  ../configure                             \
        --prefix=/usr                      \
        --host="$LFS_TGT"                  \
        --build="$(../scripts/config.guess)" \
        --disable-nscd                     \
        libc_cv_slibdir=/usr/lib           \
        --enable-kernel=5.10
  # LFS: glibc may fail as a parallel make; retry serially (resumes where it stopped).
  make || make -j1
  make DESTDIR="$LFS" install
  sed '/RTLDLIST=/s@/usr@@g' -i "$LFS/usr/bin/ldd"

  # LFS sanity checks of the new toolchain (5.5): fail hard when the output differs.
  echo 'int main(){}' | "$LFS_TGT-gcc" -x c - -v -Wl,--verbose &> dummy.log
  local interp
  interp=$("$LFS_TGT-readelf" -l a.out | sed -n 's/.*Requesting program interpreter: \(.*\)\]/\1/p')
  echo "program interpreter: $interp"
  case "$interp" in
    "$LFS"*) echo "SANITY FAIL: interpreter path contains \$LFS" >&2; return 1 ;;
    /lib64/ld-linux-x86-64.so.2) ;;
    *) echo "SANITY FAIL: unexpected interpreter '$interp'" >&2; return 1 ;;
  esac
  [ "$(grep -E -o "$LFS/lib.*/S?crt[1in].*succeeded" dummy.log | wc -l)" = 3 ] \
    || { echo "SANITY FAIL: start files" >&2; return 1; }
  grep -q "^ $LFS/usr/include\$" dummy.log      || { echo "SANITY FAIL: header search path" >&2; return 1; }
  grep -q "attempt to open $LFS/usr/lib/libc.so.6 succeeded" dummy.log \
                                                 || { echo "SANITY FAIL: libc" >&2; return 1; }
  grep -q "found ld-linux-x86-64.so.2 at $LFS/usr/lib/ld-linux-x86-64.so.2" dummy.log \
                                                 || { echo "SANITY FAIL: dynamic linker" >&2; return 1; }
  echo "glibc/toolchain sanity checks passed"
  rm -v a.out dummy.log
}

stage_libstdcxx() {         # 5.6
  unpack libstdcxx gcc-16.2.0.tar.xz
  mkdir -v build && cd build
  ../libstdc++-v3/configure      \
      --host="$LFS_TGT"          \
      --build="$(../config.guess)" \
      CXX="$LFS_TGT-gcc"         \
      --prefix=/usr              \
      --disable-multilib         \
      --disable-nls              \
      --disable-libstdcxx-pch    \
      --with-gxx-include-dir="/tools/$LFS_TGT/include/c++/16.2.0"
  make
  make DESTDIR="$LFS" install
  rm -v "$LFS"/usr/lib/lib{stdc++{,exp,fs},supc++}.la
}
