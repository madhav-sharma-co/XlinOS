# shellcheck shell=bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# LFS 13.1 (systemd) chapter 8, last part: E2fsprogs, stripping, cleaning up (8.82 - 8.85).

stage_e2fsprogs() {             # 8.82
  unpack e2fsprogs e2fsprogs-1.47.4.tar.gz
  mkdir -v build
  cd build
  ../configure --prefix=/usr       \
               --sysconfdir=/etc   \
               --enable-elf-shlibs \
               --disable-libblkid  \
               --disable-libuuid   \
               --disable-uuidd     \
               --disable-fsck
  make
  make install
  rm -fv /usr/lib/{libcom_err,libe2p,libext2fs,libss}.a
  gunzip -v /usr/share/info/libext2fs.info.gz
  install-info --dir-file=/usr/share/info/dir /usr/share/info/libext2fs.info
  makeinfo -o      doc/com_err.info ../lib/et/com_err.texinfo
  install -v -m644 doc/com_err.info /usr/share/info
  install-info --dir-file=/usr/share/info/dir /usr/share/info/com_err.info
}

# 8.84 Stripping. Version-dependent library names are resolved with globs and must match exactly
# one file, so a version bump fails loudly instead of leaving a library unstripped or breaking it.
_one() {                        # _one DIR GLOB -> prints the single basename matching
  local d=$1 g=$2 m
  m=$(cd "$d" && compgen -G "$g" || true)
  [ -n "$m" ] && [ "$(printf '%s\n' "$m" | wc -l)" = 1 ] || { echo "expected exactly one $d/$g, got: $m" >&2; return 1; }
  printf '%s\n' "$m"
}

stage_stripping() {             # 8.84
  local save_usrlib online_usrbin online_usrlib LIB BIN i
  save_usrlib="$(cd /usr/lib; ls ld-linux*[^g])
               libc.so.6
               libthread_db.so.1
               $(_one /usr/lib 'libquadmath.so.0.0.*')
               $(_one /usr/lib 'libstdc++.so.6.0.*[0-9]')
               $(_one /usr/lib 'libitm.so.1.0.*')
               $(_one /usr/lib 'libatomic.so.1.2.*')"
  cd /usr/lib
  for LIB in $save_usrlib; do
    objcopy --only-keep-debug --compress-debug-sections=zstd "$LIB" "$LIB.dbg"
    cp "$LIB" "/tmp/$LIB"
    strip --strip-unneeded "/tmp/$LIB"
    objcopy --add-gnu-debuglink="$LIB.dbg" "/tmp/$LIB"
    install -vm755 "/tmp/$LIB" /usr/lib
    rm "/tmp/$LIB"
  done

  online_usrbin="bash find strip"
  online_usrlib="$(_one /usr/lib 'libbfd-*.so')
                 $(_one /usr/lib 'libsframe.so.3.0.*')
                 $(_one /usr/lib 'libhistory.so.8.*')
                 $(_one /usr/lib 'libncursesw.so.6.*')
                 libm.so.6
                 $(_one /usr/lib 'libreadline.so.8.*')
                 $(_one /usr/lib 'libz.so.1.*')
                 $(_one /usr/lib 'libzstd.so.1.*')
                 $(cd /usr/lib; find libnss*.so* -type f)"

  for BIN in $online_usrbin; do
    cp "/usr/bin/$BIN" "/tmp/$BIN"
    strip --strip-unneeded "/tmp/$BIN"
    install -vm755 "/tmp/$BIN" /usr/bin
    rm "/tmp/$BIN"
  done
  for LIB in $online_usrlib; do
    cp "/usr/lib/$LIB" "/tmp/$LIB"
    strip --strip-unneeded "/tmp/$LIB"
    install -vm755 "/tmp/$LIB" /usr/lib
    rm "/tmp/$LIB"
  done

  # Files that are scripts, not ELF, make strip complain; the book says to ignore those.
  for i in $(find /usr/lib -type f -name '*.so*' ! -name '*dbg') \
           $(find /usr/lib -type f -name '*.a')                  \
           $(find /usr/bin /usr/sbin /usr/libexec -type f); do
    case "$online_usrbin $online_usrlib $save_usrlib" in
      *"$(basename "$i")"* ) ;;
      * ) strip --strip-unneeded "$i" 2>/dev/null || true ;;
    esac
  done
}

stage_cleanup() {               # 8.85
  # XLINOS: "rm -rf /tmp/{*,.*}" of the book is written so it does not touch "." and "..".
  find /tmp -mindepth 1 -maxdepth 1 -exec rm -rf {} +
  find /usr/lib /usr/libexec -name '*.la' -delete
  # the temporary cross compiler left over from chapters 5-7
  find /usr -depth -name "$(uname -m)-lfs-linux-gnu*" | xargs -r rm -rf
  # XLINOS: no "tester" user exists in this build (package test suites are skipped), so the
  # book's "userdel -r tester" has nothing to do.
  # XLINOS: do not ship the machine id of the build; systemd creates it at first boot.
  : > /etc/machine-id
}
