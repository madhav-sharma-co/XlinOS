# shellcheck shell=bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# LFS 13.1 (systemd) chapter 8, third part (8.33 onward), inside the chroot.
# XLINOS: package test suites are not run (see stages-ch8a.sh).

stage_ncurses_final() {         # 8.33
  unpack ncurses ncurses-6.6.tar.gz
  ./configure --prefix=/usr           \
              --mandir=/usr/share/man \
              --with-shared           \
              --without-debug         \
              --without-normal        \
              --with-cxx-shared       \
              --enable-pc-files       \
              --with-pkg-config-libdir=/usr/lib/pkgconfig
  make
  make DESTDIR=$PWD/dest install
  sed -e 's/^#if.*XOPEN.*$/#if 1/' -i dest/usr/include/curses.h
  cp --remove-destination -av dest/* /
  for lib in ncurses form panel menu ; do
    ln -sfv lib${lib}w.so /usr/lib/lib${lib}.so
    ln -sfv ${lib}w.pc    /usr/lib/pkgconfig/${lib}.pc
  done
  ln -sfv libncursesw.so /usr/lib/libcurses.so
  cp -v -R doc -T /usr/share/doc/ncurses-6.6
}

stage_sed_final() {             # 8.34
  unpack sed sed-4.10.tar.xz
  ./configure --prefix=/usr
  make
  make html
  make install
  install -vDm644 doc/sed.html -t /usr/share/doc/sed-4.10
}

stage_psmisc() {                # 8.35
  unpack psmisc psmisc-23.7.tar.xz
  ./configure --prefix=/usr
  make
  make install
}

stage_gettext_final() {         # 8.36
  unpack gettext gettext-1.0.tar.xz
  ./configure --prefix=/usr --disable-static --docdir=/usr/share/doc/gettext-1.0
  make
  make install
  chmod -v 0755 /usr/lib/preloadable_libintl.so
}

stage_bison_final() {           # 8.37
  unpack bison bison-3.8.2.tar.xz
  ./configure --prefix=/usr --docdir=/usr/share/doc/bison-3.8.2
  make
  make install
}

stage_grep_final() {            # 8.38
  unpack grep grep-3.12.tar.xz
  sed -i "s/echo/#echo/" src/egrep.sh
  ./configure --prefix=/usr
  make
  make install
}

stage_bash_final() {            # 8.39
  unpack bash bash-5.3.tar.gz
  ./configure --prefix=/usr             \
              --without-bash-malloc     \
              --with-installed-readline \
              --docdir=/usr/share/doc/bash-5.3
  make
  make install
}

stage_libtool() {               # 8.40
  unpack libtool libtool-2.6.2.tar.xz
  ./configure --prefix=/usr
  make
  make install
  rm -fv /usr/lib/libltdl.a
}

stage_gdbm() {                  # 8.41
  unpack gdbm gdbm-1.26.tar.gz
  ./configure --prefix=/usr --disable-static --enable-libgdbm-compat
  make
  make install
}

stage_gperf() {                 # 8.42
  unpack gperf gperf-3.3.tar.gz
  ./configure --prefix=/usr --docdir=/usr/share/doc/gperf-3.3
  make
  make install
}

stage_expat() {                 # 8.43
  unpack expat expat-2.8.3.tar.xz
  ./configure --prefix=/usr --disable-static --docdir=/usr/share/doc/expat-2.8.3
  make
  make install
  install -v -m644 doc/*.{html,css} /usr/share/doc/expat-2.8.3
}

stage_inetutils() {             # 8.44
  unpack inetutils inetutils-2.8.tar.gz
  sed -i 's/def HAVE_TERMCAP_TGETENT/ 1/' telnet/telnet.c
  ./configure --prefix=/usr        \
              --bindir=/usr/bin    \
              --localstatedir=/var \
              --disable-logger     \
              --disable-whois      \
              --disable-rcp        \
              --disable-rexec      \
              --disable-rlogin     \
              --disable-rsh        \
              --disable-servers
  make
  make install
  mv -v /usr/{,s}bin/ifconfig
}

stage_less() {                  # 8.45
  unpack less less-704.tar.gz
  ./configure --prefix=/usr --sysconfdir=/etc
  make
  make install
}

stage_perl_final() {            # 8.46
  unpack perl perl-5.44.0.tar.xz
  export BUILD_ZLIB=False
  export BUILD_BZIP2=0
  sh Configure -des                                         \
               -D prefix=/usr                               \
               -D vendorprefix=/usr                         \
               -D privlib=/usr/lib/perl5/5.44/core_perl     \
               -D archlib=/usr/lib/perl5/5.44/core_perl     \
               -D sitelib=/usr/lib/perl5/5.44/site_perl     \
               -D sitearch=/usr/lib/perl5/5.44/site_perl    \
               -D vendorlib=/usr/lib/perl5/5.44/vendor_perl \
               -D vendorarch=/usr/lib/perl5/5.44/vendor_perl \
               -D man1dir=/usr/share/man/man1               \
               -D man3dir=/usr/share/man/man3               \
               -D pager="/usr/bin/less -isR"                \
               -D useshrplib                                \
               -D usethreads
  make
  make install
  unset BUILD_ZLIB BUILD_BZIP2
}

stage_autoconf() {              # 8.47
  unpack autoconf autoconf-2.73.tar.xz
  ./configure --prefix=/usr
  make
  make install
}

stage_automake() {              # 8.48
  unpack automake automake-1.18.1.tar.xz
  ./configure --prefix=/usr --docdir=/usr/share/doc/automake-1.18.1
  make
  make install
}

stage_openssl() {               # 8.49
  unpack openssl openssl-4.0.1.tar.gz
  ./config --prefix=/usr         \
           --openssldir=/etc/ssl \
           --libdir=lib          \
           shared                \
           zlib-dynamic
  make
  make INSTALL_LIBS= MANSUFFIX=ssl install
  mv -v /usr/share/doc/openssl /usr/share/doc/openssl-4.0.1
  cp -vfr doc/* /usr/share/doc/openssl-4.0.1
}

stage_libelf() {                # 8.50 (Libelf from elfutils)
  unpack elfutils elfutils-0.195.tar.bz2
  ./configure --prefix=/usr        \
              --disable-debuginfod \
              --enable-libdebuginfod=dummy
  make -C lib
  make -C libelf
  make -C libelf install
  install -vm644 config/libelf.pc /usr/lib/pkgconfig
  rm -v /usr/lib/libelf.a
}

stage_libffi() {                # 8.51
  unpack libffi libffi-3.8.0.tar.gz
  # XLINOS: generic code (no CPU-specific tuning), so the image runs on any x86-64 CPU.
  ./configure --prefix=/usr --disable-static --without-gcc-arch
  make
  make install
}

stage_sqlite() {                # 8.52
  unpack sqlite sqlite-autoconf-3530400.tar.gz
  ./configure --prefix=/usr     \
              --disable-static  \
              --enable-fts{4,5} \
              CPPFLAGS="-D SQLITE_ENABLE_COLUMN_METADATA=1 \
                        -D SQLITE_ENABLE_UNLOCK_NOTIFY=1   \
                        -D SQLITE_ENABLE_DBSTAT_VTAB=1     \
                        -D SQLITE_SECURE_DELETE=1"
  make LDFLAGS.rpath=""
  make install
  python3 -m zipfile -e "$SRC/sqlite-doc-3530400.zip" "$BUILD"
  cp -v -R "$BUILD/sqlite-doc-3530400" -T /usr/share/doc/sqlite-3.53.4
}

stage_mpdecimal() {             # 8.53
  unpack mpdecimal mpdecimal-4.0.1.tar.gz
  ./configure --prefix=/usr --disable-static --docdir=/usr/share/doc/mpdecimal-4.0.1
  make
  make install
}

stage_python_final() {          # 8.54
  unpack Python Python-3.14.7.tar.xz
  patch -Np1 -i "$SRC/Python-3.14.7-openssl_4-1.patch"
  ./configure --prefix=/usr          \
              --enable-shared        \
              --with-system-expat    \
              --enable-optimizations \
              --without-static-libpython
  make
  make install
  # XLINOS: the book's optional pip.conf; silences root/offline pip warnings.
  cat > /etc/pip.conf << "EOF"
[global]
root-user-action = ignore
disable-pip-version-check = true
EOF
}

# Python wheel-based installs (8.55-8.59): build a wheel, install offline.
pip_wheel_install() {           # pip_wheel_install NAME ARCHIVE DIST
  unpack "$1" "$2"
  pip3 wheel -w dist --no-cache-dir --no-build-isolation --no-deps "$PWD"
  pip3 install --no-index --find-links dist "$3"
}

stage_flit_core() { pip_wheel_install flit_core flit_core-4.0.2.tar.gz flit_core; }   # 8.55
stage_packaging() { pip_wheel_install packaging packaging-26.3.tar.gz packaging; }    # 8.56
stage_wheel()     { pip_wheel_install wheel wheel-0.48.0.tar.gz wheel; }              # 8.57
stage_setuptools() { pip_wheel_install setuptools setuptools-84.0.0.tar.gz setuptools; }  # 8.58

stage_meson() {                 # 8.59
  pip_wheel_install meson meson-1.12.0.tar.gz meson
  install -vDm644 data/shell-completions/bash/meson /usr/share/bash-completion/completions/meson
  install -vDm644 data/shell-completions/zsh/_meson /usr/share/zsh/site-functions/_meson
}

stage_kmod() {                  # 8.60
  unpack kmod kmod-34.2.tar.xz
  mkdir -p build
  cd build
  meson setup --prefix=/usr .. --buildtype=release -D manpages=false
  ninja
  ninja install
}

stage_coreutils_final() {       # 8.61
  unpack coreutils coreutils-9.11.tar.xz
  patch -Np1 -i "$SRC/coreutils-9.11-i18n-1.patch"
  autoreconf -fv
  automake -af
  FORCE_UNSAFE_CONFIGURE=1 ./configure --prefix=/usr
  make
  make install
  mv -v /usr/bin/chroot /usr/sbin
  mv -v /usr/share/man/man1/chroot.1 /usr/share/man/man8/chroot.8
  sed -i 's/"1"/"8"/' /usr/share/man/man8/chroot.8
}

stage_diffutils_final() {       # 8.62
  unpack diffutils diffutils-3.12.tar.xz
  ./configure --prefix=/usr
  make
  make install
}

stage_findutils_final() {       # 8.63
  unpack findutils findutils-4.11.0.tar.xz
  ./configure --prefix=/usr --localstatedir=/var/lib/locate
  make
  make install
}

stage_groff() {                 # 8.64
  unpack groff groff-1.24.1.tar.gz
  # XLINOS: default paper size A4 (overridable via /etc/papersize).
  PAGE=A4 ./configure --prefix=/usr
  make -j1
  make install
}

stage_grub() {                  # 8.65 (BIOS + 64-bit UEFI; 32-bit UEFI is not built)
  unpack grub grub-2.14.tar.xz
  unset CFLAGS CPPFLAGS CXXFLAGS LDFLAGS
  sed 's/--image-base/--nonexist-linker-option/' -i configure
  ./configure --prefix=/usr     \
              --sysconfdir=/etc \
              --disable-efiemu  \
              --disable-werror
  make
  make install
  make clean
  ./configure --prefix=/usr       \
              --sysconfdir=/etc   \
              --target=x86_64     \
              --with-platform=efi \
              --disable-efiemu    \
              --disable-werror
  make
  make install
}

stage_gzip() {                  # 8.66
  unpack gzip gzip-1.14.tar.xz
  ./configure --prefix=/usr
  make
  make install
}

stage_iproute2() {              # 8.67
  unpack iproute2 iproute2-7.1.0.tar.xz
  sed -i /ARPD/d Makefile
  rm -fv man/man8/arpd.8
  make NETNS_RUN_DIR=/run/netns
  make SBINDIR=/usr/sbin install
  install -vDm644 COPYING README* -t /usr/share/doc/iproute2-7.1.0
}

stage_kbd() {                   # 8.68
  unpack kbd kbd-2.10.0.tar.xz
  patch -Np1 -i "$SRC/kbd-2.10.0-backspace-1.patch"
  sed -i '/RESIZECONS_PROGS=/s/yes/no/' configure
  sed -i 's/resizecons.8 //' docs/man/man8/Makefile.in
  ./configure --prefix=/usr --disable-vlock
  make
  make install
  cp -R -v docs/doc -T /usr/share/doc/kbd-2.10.0
}

stage_libpipeline() {           # 8.69
  unpack libpipeline libpipeline-1.5.8.tar.gz
  ./configure --prefix=/usr
  make
  make install
}

stage_make_final() {            # 8.70
  unpack make make-4.4.1.tar.gz
  ./configure --prefix=/usr
  make
  make install
}

stage_patch_final() {           # 8.71
  unpack patch patch-2.8.tar.xz
  ./configure --prefix=/usr
  make
  make install
}

stage_tar_final() {             # 8.72
  unpack tar tar-1.35.tar.xz
  patch -Np1 -i "$SRC/tar-1.35-acl_fix-1.patch"
  FORCE_UNSAFE_CONFIGURE=1 ./configure --prefix=/usr
  make
  make install
  make -C doc install-html docdir=/usr/share/doc/tar-1.35
}

stage_texinfo_final() {         # 8.73
  unpack texinfo texinfo-7.3.tar.xz
  ./configure --prefix=/usr
  make
  make install
}

stage_vim() {                   # 8.74
  unpack vim vim-9.2.1025.tar.gz
  echo '#define SYS_VIMRC_FILE "/etc/vimrc"' >> src/feature.h
  ./configure --prefix=/usr
  make
  make install
  ln -sv vim /usr/bin/vi
  for L in /usr/share/man/{,*/}man1/vim.1; do
    ln -sv vim.1 "$(dirname "$L")/vi.1"
  done
  ln -sv ../vim/vim92/doc /usr/share/doc/vim-9.2.1025
  cat > /etc/vimrc << "EOF2"
" Begin /etc/vimrc

" Ensure defaults are set before customizing settings, not after
source $VIMRUNTIME/defaults.vim
let skip_defaults_vim=1

set nocompatible
set backspace=2
set mouse=
syntax on
if (&term == "xterm") || (&term == "putty")
  set background=dark
endif

" End /etc/vimrc
EOF2
}

stage_markupsafe() { pip_wheel_install markupsafe markupsafe-3.0.3.tar.gz Markupsafe; }  # 8.75
stage_jinja2()     { pip_wheel_install jinja2 jinja2-3.1.6.tar.gz Jinja2; }              # 8.76

stage_systemd() {               # 8.77
  unpack systemd systemd-261.2.tar.gz
  sed -e 's/GROUP="render"/GROUP="video"/' \
      -e 's/GROUP="sgx", //'               \
      -i rules.d/50-udev-default.rules.in
  mkdir -p build
  cd build
  meson setup ..                \
        --prefix=/usr           \
        --buildtype=release     \
        -D default-dnssec=no    \
        -D firstboot=false      \
        -D install-tests=false  \
        -D ldconfig=false       \
        -D sysusers=false       \
        -D rpmmacrosdir=no      \
        -D homed=disabled       \
        -D man=disabled         \
        -D mode=release         \
        -D pamconfdir=no        \
        -D dev-kvm-mode=0660    \
        -D nobody-group=nogroup \
        -D sysupdate=disabled   \
        -D ukify=disabled       \
        -D docdir=/usr/share/doc/systemd-261.2
  ninja
  ninja install
  tar -xf "$SRC/systemd-man-pages-261.2.tar.xz" \
      --no-same-owner --strip-components=1      \
      -C /usr/share/man
  systemd-machine-id-setup
  systemctl preset-all
}

stage_dbus() {                  # 8.78
  unpack dbus dbus-1.16.2.tar.xz
  mkdir build
  cd build
  meson setup --prefix=/usr --buildtype=release --wrap-mode=nofallback ..
  ninja
  ninja install
  ln -sfv /etc/machine-id /var/lib/dbus
}

stage_man_db() {                # 8.79
  unpack man-db man-db-2.13.1.tar.xz
  ./configure --prefix=/usr                         \
              --docdir=/usr/share/doc/man-db-2.13.1 \
              --sysconfdir=/etc                     \
              --disable-setuid                      \
              --enable-cache-owner=bin              \
              --with-browser=/usr/bin/lynx          \
              --with-vgrind=/usr/bin/vgrind         \
              --with-grap=/usr/bin/grap
  make
  make install
}

stage_procps_ng() {            # 8.80
  unpack procps-ng procps-ng-4.0.7.tar.xz
  ./configure --prefix=/usr                           \
              --docdir=/usr/share/doc/procps-ng-4.0.7 \
              --disable-static                        \
              --disable-kill                          \
              --enable-watch8bit                      \
              --with-systemd
  make
  make install
}

stage_util_linux_final() {     # 8.81
  unpack util-linux util-linux-2.42.2.tar.xz
  ./configure --bindir=/usr/bin     \
              --libdir=/usr/lib     \
              --runstatedir=/run    \
              --sbindir=/usr/sbin   \
              --disable-chfn-chsh   \
              --disable-login       \
              --disable-nologin     \
              --disable-su          \
              --disable-setpriv     \
              --disable-runuser     \
              --disable-pylibmount  \
              --disable-liblastlog2 \
              --disable-static      \
              --without-python      \
              ADJTIME_PATH=/var/lib/hwclock/adjtime \
              --docdir=/usr/share/doc/util-linux-2.42.2
  make
  make install
}
