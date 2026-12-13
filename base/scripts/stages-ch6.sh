# shellcheck shell=bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# LFS 13.1 (systemd) chapter 6 "Cross Compiling Temporary Tools".
# Commands follow https://www.linuxfromscratch.org/lfs/view/13.1-systemd/ ; deviations are marked "XLINOS:".

stage_m4() {                # 6.2
  mkdir -p "$LFS/usr/share"
  cat > "$LFS/usr/share/config.site" << 'EOT'
ac_cv_func_posix_spawn_file_actions_addchdir=yes
ac_cv_func_posix_spawn_file_actions_addfchdir=yes
EOT
  unpack m4 m4-1.4.21.tar.xz
  ./configure --prefix=/usr --host="$LFS_TGT" --build="$(build-aux/config.guess)"
  make
  make DESTDIR="$LFS" install
}

stage_ncurses() {           # 6.3
  unpack ncurses ncurses-6.6.tar.gz
  mkdir build
  pushd build
    ../configure --prefix="$LFS/tools" AWK=gawk
    make -C include
    make -C progs tic
    install progs/tic "$LFS/tools/bin"
  popd
  ./configure --prefix=/usr                \
              --host="$LFS_TGT"            \
              --build="$(./config.guess)"  \
              --mandir=/usr/share/man      \
              --with-manpage-format=normal \
              --with-shared                \
              --without-normal             \
              --with-cxx-shared            \
              --without-debug              \
              --without-ada                \
              --disable-stripping          \
              AWK=gawk
  make
  make DESTDIR="$LFS" install
  ln -sv libncursesw.so "$LFS/usr/lib/libncurses.so"
  sed -e 's/^#if.*XOPEN.*$/#if 1/' -i "$LFS/usr/include/curses.h"
}

stage_bash() {              # 6.4
  unpack bash bash-5.3.tar.gz
  ./configure --prefix=/usr                      \
              --build="$(sh support/config.guess)" \
              --host="$LFS_TGT"                  \
              --without-bash-malloc
  make
  make DESTDIR="$LFS" install
  ln -sv bash "$LFS/bin/sh"
}

stage_coreutils() {         # 6.5
  unpack coreutils coreutils-9.11.tar.xz
  ./configure --prefix=/usr                     \
              --host="$LFS_TGT"                 \
              --build="$(build-aux/config.guess)" \
              --enable-install-program=hostname
  make
  make DESTDIR="$LFS" install
  mv -v "$LFS/usr/bin/chroot" "$LFS/usr/sbin"
  mkdir -pv "$LFS/usr/share/man/man8"
  mv -v "$LFS/usr/share/man/man1/chroot.1" "$LFS/usr/share/man/man8/chroot.8"
  sed -i 's/"1"/"8"/' "$LFS/usr/share/man/man8/chroot.8"
}

stage_diffutils() {         # 6.6
  unpack diffutils diffutils-3.12.tar.xz
  ./configure --prefix=/usr --host="$LFS_TGT" \
              gl_cv_func_strcasecmp_works=yes \
              --build="$(./build-aux/config.guess)"
  make
  make DESTDIR="$LFS" install
}

stage_file() {              # 6.7
  unpack file file-5.48.tar.gz
  mkdir build
  pushd build
    ../configure --disable-bzlib      \
                 --disable-libseccomp \
                 --disable-xzlib      \
                 --disable-zlib
    make
  popd
  ./configure --prefix=/usr --host="$LFS_TGT" --build="$(./config.guess)"
  make FILE_COMPILE="$(pwd)/build/src/file"
  make DESTDIR="$LFS" install
  rm -v "$LFS/usr/lib/libmagic.la"
}

stage_findutils() {         # 6.8
  unpack findutils findutils-4.11.0.tar.xz
  ./configure --prefix=/usr                   \
              --localstatedir=/var/lib/locate \
              --host="$LFS_TGT"               \
              --build="$(build-aux/config.guess)"
  make
  make DESTDIR="$LFS" install
}

stage_gawk() {              # 6.9
  unpack gawk gawk-5.4.1.tar.xz
  sed -i 's/extras//' Makefile.in
  ./configure --prefix=/usr --host="$LFS_TGT" --build="$(build-aux/config.guess)"
  make
  make DESTDIR="$LFS" install
}

stage_grep() {              # 6.10
  unpack grep grep-3.12.tar.xz
  ./configure --prefix=/usr --host="$LFS_TGT" --build="$(./build-aux/config.guess)"
  make
  make DESTDIR="$LFS" install
}

stage_gzip() {              # 6.11
  unpack gzip gzip-1.14.tar.xz
  ./configure --prefix=/usr --host="$LFS_TGT"
  make
  make DESTDIR="$LFS" install
}

stage_make() {              # 6.12
  unpack make make-4.4.1.tar.gz
  ./configure --prefix=/usr --host="$LFS_TGT" --build="$(build-aux/config.guess)"
  make
  make DESTDIR="$LFS" install
}

stage_patch() {             # 6.13
  unpack patch patch-2.8.tar.xz
  ./configure --prefix=/usr --host="$LFS_TGT" --build="$(build-aux/config.guess)"
  make
  make DESTDIR="$LFS" install
}

stage_sed() {               # 6.14
  unpack sed sed-4.10.tar.xz
  ./configure --prefix=/usr --host="$LFS_TGT" --build="$(./build-aux/config.guess)"
  make
  make DESTDIR="$LFS" install
}

stage_tar() {               # 6.15
  unpack tar tar-1.35.tar.xz
  ./configure --prefix=/usr --host="$LFS_TGT" --build="$(build-aux/config.guess)"
  make
  make DESTDIR="$LFS" install
}

stage_xz() {                # 6.16
  unpack xz xz-5.8.3.tar.xz
  ./configure --prefix=/usr                     \
              --host="$LFS_TGT"                 \
              --build="$(build-aux/config.guess)" \
              --disable-static                  \
              --docdir=/usr/share/doc/xz-5.8.3
  make
  make DESTDIR="$LFS" install
  rm -v "$LFS/usr/lib/liblzma.la"
}

stage_binutils_pass2() {    # 6.17
  unpack binutils-pass2 binutils-2.47.tar.xz
  # The book edits a fixed line of the bundled libtool. XLINOS: fail loudly if that line moved,
  # instead of silently not applying the workaround.
  sed -n '6031p' ltmain.sh | grep -qF '$add_dir' \
    || { echo "ltmain.sh line 6031 does not contain \$add_dir: the LFS workaround no longer applies" >&2; return 1; }
  sed '6031s/$add_dir//' -i ltmain.sh
  mkdir -v build && cd build
  ../configure                     \
      --prefix=/usr                \
      --build="$(../config.guess)" \
      --host="$LFS_TGT"            \
      --disable-nls                \
      --enable-shared              \
      --enable-gprofng=no          \
      --disable-werror             \
      --enable-64-bit-bfd          \
      --enable-new-dtags           \
      --enable-default-hash-style=gnu
  make
  make DESTDIR="$LFS" install
  rm -v "$LFS"/usr/lib/lib{bfd,ctf,ctf-nobfd,opcodes,sframe}.{a,la}
}

stage_gcc_pass2() {         # 6.18
  unpack gcc-pass2 gcc-16.2.0.tar.xz
  unpack_into mpfr mpfr-4.2.2.tar.xz
  unpack_into gmp  gmp-6.3.0.tar.xz
  unpack_into mpc  mpc-1.4.1.tar.xz
  case $(uname -m) in
    x86_64) sed -e '/m64=/s/lib64/lib/' -i.orig gcc/config/i386/t-linux64 ;;
  esac
  mkdir -v build && cd build
  ../configure                     \
      --build="$(../config.guess)" \
      --host="$LFS_TGT"            \
      --target="$LFS_TGT"          \
      --prefix=/usr                \
      --with-build-sysroot="$LFS"  \
      --enable-default-pie         \
      --enable-default-ssp         \
      --disable-fixincludes        \
      --disable-nls                \
      --disable-multilib           \
      --disable-libatomic          \
      --disable-libgomp            \
      --disable-libquadmath        \
      --disable-libsanitizer       \
      --disable-libssp             \
      --disable-libvtv             \
      --enable-languages=c,c++     \
      CXX_FOR_TARGET="$LFS_TGT-gcc -nostdinc++" \
      LDFLAGS_FOR_TARGET="-L$PWD/$LFS_TGT/libgcc" \
      target_configargs=gcc_cv_target_thread_file=posix
  make
  make DESTDIR="$LFS" install
  ln -sv gcc "$LFS/usr/bin/cc"
}
