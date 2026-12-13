# shellcheck shell=bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# LFS 13.1 (systemd) chapter 8, first part (8.3 to 8.22), inside the chroot.
# XLINOS: package test suites ("make check" etc.) are NOT run in X3b-1. Tcl, Expect and DejaGNU
# (8.17 to 8.19) are needed only by test suites and are therefore skipped here.

stage_man_pages() {             # 8.3
  unpack man-pages man-pages-6.18.tar.xz
  rm -v man3/crypt*
  make -R GIT=false prefix=/usr install
}

stage_iana_etc() {              # 8.4
  unpack iana-etc iana-etc-20260805.tar.gz
  cp -v services protocols /etc
}

stage_glibc_final() {           # 8.5
  unpack glibc glibc-2.44.tar.xz
  patch -Np1 -i "$SRC/glibc-fhs-1.patch"
  patch -Np1 -i "$SRC/glibc-2.44-upstream_fixes-1.patch"
  mkdir -v build && cd build
  ../configure --prefix=/usr                   \
               --disable-werror                \
               --disable-nscd                  \
               libc_cv_slibdir=/usr/lib        \
               --enable-stack-protector=strong \
               --enable-kernel=5.10
  make
  # XLINOS: the glibc test suite ("make check") is not run here (decision: skip test suites in X3b-1).
  touch /etc/ld.so.conf
  sed '/test-installation/s@$(PERL)@echo not running@' -i ../Makefile
  make install
  sed '/RTLDLIST=/s@/usr@@g' -i /usr/bin/ldd

  # Locales. XLINOS: only C.UTF-8 and en_US (the full test-coverage set of the book is not needed
  # while test suites are skipped).
  localedef -i C -f UTF-8 C.UTF-8
  localedef -i en_US -f ISO-8859-1 en_US
  localedef -i en_US -f UTF-8 en_US.UTF-8

  cat > /etc/nsswitch.conf << "EOT"
# Begin /etc/nsswitch.conf

passwd: files systemd
group: files systemd
shadow: files systemd

hosts: mymachines resolve [!UNAVAIL=return] files myhostname dns
networks: files

protocols: files
services: files
ethers: files
rpc: files

# End /etc/nsswitch.conf
EOT

  # Time zone data
  mkdir -p /build/tzdata
  tar -xf "$SRC/tzdata2026c.tar.gz" -C /build/tzdata
  ( cd /build/tzdata
    ZONEINFO=/usr/share/zoneinfo
    mkdir -pv $ZONEINFO/{posix,right}
    for tz in etcetera southamerica northamerica europe africa antarctica \
              asia australasia backward; do
      zic -L /dev/null   -d $ZONEINFO       ${tz}
      zic -L /dev/null   -d $ZONEINFO/posix ${tz}
      zic -L leapseconds -d $ZONEINFO/right ${tz}
    done
    cp -v zone.tab zone1970.tab iso3166.tab $ZONEINFO
    zic -d $ZONEINFO -p America/New_York )
  # XLINOS: the book asks the builder to pick a zone with tzselect; the base defaults to UTC.
  ln -sfv /usr/share/zoneinfo/UTC /etc/localtime

  cat > /etc/ld.so.conf << "EOT"
# Begin /etc/ld.so.conf
/usr/local/lib
/opt/lib
EOT
  cat >> /etc/ld.so.conf << "EOT"
# Add an include directory
include /etc/ld.so.conf.d/*.conf
EOT
  mkdir -pv /etc/ld.so.conf.d
}

stage_zlib_final() {            # 8.6
  unpack zlib zlib-1.3.2.tar.gz
  ./configure --prefix=/usr
  make
  make install
  rm -fv /usr/lib/libz.a
}

stage_bzip2() {                 # 8.7
  unpack bzip2 bzip2-1.0.8.tar.gz
  patch -Np1 -i "$SRC/bzip2-1.0.8-install_docs-1.patch"
  sed -i 's@\(ln -s -f \)$(PREFIX)/bin/@\1@' Makefile
  sed -i "s@(PREFIX)/man@(PREFIX)/share/man@g" Makefile
  make -f Makefile-libbz2_so
  make clean
  make
  make PREFIX=/usr install
  cp -av libbz2.so.* /usr/lib
  ln -sfv libbz2.so.1.0.8 /usr/lib/libbz2.so
  ln -sfv libbz2.so.1.0.8 /usr/lib/libbz2.so.1
  cp -v bzip2-shared /usr/bin/bzip2
  for i in /usr/bin/{bzcat,bunzip2}; do
    ln -sfv bzip2 $i
  done
  rm -fv /usr/lib/libbz2.a
}

stage_xz_final() {              # 8.8
  unpack xz xz-5.8.3.tar.xz
  ./configure --prefix=/usr --disable-static --docdir=/usr/share/doc/xz-5.8.3
  make
  make install
}

stage_lz4() {                   # 8.9
  unpack lz4 lz4-1.10.0.tar.gz
  make BUILD_STATIC=no PREFIX=/usr
  make BUILD_STATIC=no PREFIX=/usr install
}

stage_zstd() {                  # 8.10
  unpack zstd zstd-1.5.7.tar.gz
  make prefix=/usr
  make prefix=/usr install
  rm -v /usr/lib/libzstd.a
}

stage_file_final() {            # 8.11
  unpack file file-5.48.tar.gz
  ./configure --prefix=/usr
  make
  make install
}

stage_readline() {              # 8.12
  unpack readline readline-8.3.tar.gz
  sed -i '/MV.*old/d' Makefile.in
  sed -i '/{OLDSUFF}/c:' support/shlib-install
  sed -i 's/-Wl,-rpath,[^ ]*//' support/shobj-conf
  sed -e '270a\
     else\
       chars_avail = 1;'      \
      -e '288i\   result = -1;' \
      -i.orig input.c
  ./configure --prefix=/usr --disable-static --with-curses --docdir=/usr/share/doc/readline-8.3
  make SHLIB_LIBS="-lncursesw"
  make install
  install -v -m644 doc/*.{ps,pdf,html,dvi} /usr/share/doc/readline-8.3
}

stage_pcre2() {                 # 8.13
  unpack pcre2 pcre2-10.47.tar.bz2
  ./configure --prefix=/usr                       \
              --docdir=/usr/share/doc/pcre2-10.47 \
              --enable-unicode                    \
              --enable-jit                        \
              --enable-pcre2-16                   \
              --enable-pcre2-32                   \
              --enable-pcre2grep-libz             \
              --enable-pcre2grep-libbz2           \
              --enable-pcre2test-libreadline      \
              --disable-static
  make
  make install
}

stage_m4_final() {              # 8.14
  unpack m4 m4-1.4.21.tar.xz
  ./configure --prefix=/usr
  make
  make install
}

stage_bc() {                    # 8.15
  unpack bc bc-7.0.3.tar.xz
  CC='gcc -std=c99' ./configure --prefix=/usr -G -O3 -r
  make
  make install
}

stage_flex() {                  # 8.16
  unpack flex flex-2.6.4.tar.gz
  ./configure --prefix=/usr --disable-static --docdir=/usr/share/doc/flex-2.6.4
  make
  make install
  ln -sv flex   /usr/bin/lex
  ln -sv flex.1 /usr/share/man/man1/lex.1
}

stage_ninja() {                 # 8.20
  unpack ninja ninja-1.13.2.tar.gz
  sed -i '/int Guess/a \
  int   j = 0;\
  char* jobs = getenv( "NINJAJOBS" );\
  if ( jobs != NULL ) j = atoi( jobs );\
  if ( j > 0 ) return j;\
' src/ninja.cc
  python3 configure.py --bootstrap --verbose
  install -vm755 ninja /usr/bin/
  install -vDm644 misc/bash-completion /usr/share/bash-completion/completions/ninja
  install -vDm644 misc/zsh-completion  /usr/share/zsh/site-functions/_ninja
}

stage_pkgconf() {               # 8.21
  unpack pkgconf pkgconf-3.0.5.tar.xz
  # work around the circular dependency on meson (book): meson is only unpacked, not installed
  tar -xf "$SRC/meson-1.12.0.tar.gz" -C "$BUILD"
  mkdir build
  cd    build
  python3 "$BUILD/meson-1.12.0/meson.py" setup --prefix=/usr --buildtype=release ..
  ninja
  ninja install
  mv /usr/share/doc/pkgconf{,-3.0.5}
  ln -sv pkgconf   /usr/bin/pkg-config
  ln -sv pkgconf.1 /usr/share/man/man1/pkg-config.1
}

stage_binutils_final() {        # 8.22
  unpack binutils binutils-2.47.tar.xz
  mkdir -v build && cd build
  ../configure --prefix=/usr       \
               --sysconfdir=/etc   \
               --enable-ld=default \
               --enable-plugins    \
               --enable-shared     \
               --disable-werror    \
               --enable-64-bit-bfd \
               --enable-new-dtags  \
               --with-system-zlib  \
               --with-lib-path=/usr/lib \
               --enable-default-hash-style=gnu
  make tooldir=/usr
  make tooldir=/usr install
  rm -rfv /usr/lib/lib{bfd,ctf,ctf-nobfd,gprofng,opcodes,sframe}.a \
          /usr/share/doc/gprofng/
}
