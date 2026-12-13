# shellcheck shell=bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# LFS 13.1 (systemd) chapter 8, second part (8.23 to 8.32: GMP up to the final GCC), inside the chroot.
# XLINOS: package test suites are not run (see stages-ch8a.sh).

stage_gmp() {                   # 8.23
  unpack gmp gmp-6.3.0.tar.xz
  sed -i '/long long t1;/,+1s/()/(...)/' configure
  ./configure --prefix=/usr --enable-cxx --disable-static --docdir=/usr/share/doc/gmp-6.3.0
  make
  make html
  make install
  make install-html
}

stage_mpfr() {                  # 8.24
  unpack mpfr mpfr-4.2.2.tar.xz
  ./configure --prefix=/usr --disable-static --enable-thread-safe --docdir=/usr/share/doc/mpfr-4.2.2
  make
  make html
  make install
  make install-html
}

stage_mpc() {                   # 8.25
  unpack mpc mpc-1.4.1.tar.xz
  ./configure --prefix=/usr --disable-static --docdir=/usr/share/doc/mpc-1.4.1
  make
  make html
  make install
  make install-html
}

stage_attr() {                  # 8.26
  unpack attr attr-2.6.0.tar.gz
  ./configure --prefix=/usr --disable-static --sysconfdir=/etc --docdir=/usr/share/doc/attr-2.6.0
  make
  make install
}

stage_acl() {                   # 8.27
  unpack acl acl-2.4.0.tar.xz
  ./configure --prefix=/usr --disable-static --docdir=/usr/share/doc/acl-2.4.0
  make
  make install
}

stage_libcap() {                # 8.28
  unpack libcap libcap-2.78.tar.xz
  sed -i '/install -m.*STA/d' libcap/Makefile
  make prefix=/usr lib=lib
  make prefix=/usr lib=lib install
}

stage_libxcrypt() {             # 8.29
  unpack libxcrypt libxcrypt-4.5.2.tar.xz
  sed -i '/strchr/s/const//' lib/crypt-{sm3,gost}-yescrypt.c
  ./configure --prefix=/usr                \
              --enable-hashes=strong,glibc \
              --enable-obsolete-api=no     \
              --disable-static             \
              --disable-failure-tokens
  make
  make install
}

stage_shadow() {                # 8.30
  unpack shadow shadow-4.20.2.tar.xz
  find man -name Makefile.in -exec sed -i 's/getspnam\.3 / /' {} \;
  find man -name Makefile.in -exec sed -i 's/passwd\.5 / /'   {} \;
  sed -e 's:#ENCRYPT_METHOD SHA512:ENCRYPT_METHOD YESCRYPT:' \
      -e 's:/var/spool/mail:/var/mail:'                      \
      -e '/PATH=/{s@/sbin:@@;s@/bin:@@}'                     \
      -i etc/login.defs
  touch /usr/bin/passwd
  ./configure --sysconfdir=/etc   \
              --disable-static    \
              --with-{b,yes}crypt \
              --without-libbsd    \
              --disable-logind    \
              --with-group-name-max-length=32
  make
  make exec_prefix=/usr install
  make -C man install-man
  pwconv
  grpconv
  # XLINOS: pwconv leaves the invalid field 'x' for root; lock the account explicitly instead.
  passwd -l root
  mkdir -p /etc/default
  useradd -D --gid 999
  touch /etc/sub{u,g}id
  # XLINOS: the book sets the root password here with "passwd root". X3b-1 does not set any
  # password: the root account stays locked. The password/account model belongs to the XlinOS
  # security work (SUS/SUR), not to this build step.
}

stage_gawk_final() {            # 8.31
  unpack gawk gawk-5.4.1.tar.xz
  sed -i 's/extras//' Makefile.in
  ./configure --prefix=/usr
  make
  rm -f /usr/bin/gawk-5.4.1
  make install
  ln -sv gawk.1 /usr/share/man/man1/awk.1
  install -vDm644 doc/{awkforai.txt,*.{eps,pdf,jpg}} -t /usr/share/doc/gawk-5.4.1
}

stage_gcc_final() {             # 8.32
  unpack gcc gcc-16.2.0.tar.xz
  case $(uname -m) in
    x86_64) sed -e '/m64=/s/lib64/lib/' -i.orig gcc/config/i386/t-linux64 ;;
  esac
  mkdir -v build && cd build
  ../configure --prefix=/usr            \
               LD=ld                    \
               --enable-languages=c,c++ \
               --enable-default-pie     \
               --enable-default-ssp     \
               --enable-host-pie        \
               --enable-targets=all     \
               --disable-multilib       \
               --disable-bootstrap      \
               --disable-fixincludes    \
               --with-system-zlib
  make
  ulimit -s -H unlimited
  make install
  ln -svr /usr/bin/cpp /usr/lib
  ln -sv gcc.1 /usr/share/man/man1/cc.1
  mkdir -pv /usr/lib/bfd-plugins
  ln -sfvr "$(gcc -print-prog-name=liblto_plugin.so)" /usr/lib/bfd-plugins/

  # LFS sanity checks of the final toolchain (8.32), as assertions.
  echo 'int main(){}' | cc -x c - -v -Wl,--verbose &> dummy.log
  local interp
  interp=$(readelf -l a.out | sed -n 's/.*Requesting program interpreter: \(.*\)\]/\1/p')
  [ "$interp" = /lib64/ld-linux-x86-64.so.2 ] || { echo "SANITY FAIL: interpreter '$interp'" >&2; return 1; }
  [ "$(grep -E -o '/usr/lib.*/S?crt[1in].*succeeded' dummy.log | wc -l)" = 3 ] \
    || { echo "SANITY FAIL: start files" >&2; return 1; }
  grep -q '^ /usr/include$' dummy.log || { echo "SANITY FAIL: header search path" >&2; return 1; }
  grep -q 'attempt to open /usr/lib/libc.so.6 succeeded' dummy.log \
    || { echo "SANITY FAIL: libc" >&2; return 1; }
  grep -q 'found ld-linux-x86-64.so.2 at /usr/lib/ld-linux-x86-64.so.2' dummy.log \
    || { echo "SANITY FAIL: dynamic linker" >&2; return 1; }
  echo "final toolchain sanity checks passed"
  rm -v a.out dummy.log
  mkdir -pv /usr/share/gdb/auto-load/usr/lib
  mv -v /usr/lib/*gdb.py /usr/share/gdb/auto-load/usr/lib
}
