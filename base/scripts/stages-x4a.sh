# shellcheck shell=bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Stages of step X4a (Linux-PAM and shadow with PAM). Sourced by in-chroot-x4a.sh.

stage_linux_pam() {              # BLFS: Linux-PAM-1.7.4
  unpack linux-pam Linux-PAM-1.7.4.tar.xz
  mkdir build; cd build
  meson setup .. --prefix=/usr --buildtype=release \
    -D docs=disabled \
    -D docdir=/usr/share/doc/Linux-PAM-1.7.4
  ninja
  ninja install
  chmod 4755 /usr/sbin/unix_chkpwd
  # XLINOS: BLFS says "rm -rf /usr/lib/systemd" here. On a systemd system that would delete systemd itself,
  # so only the unit file shipped by Linux-PAM is removed.
  rm -fv /usr/lib/systemd/system/pam_namespace.service
  [ -x /usr/lib/systemd/systemd ] || { echo "systemd is missing after the Linux-PAM install" >&2; exit 1; }
  install -vdm755 /etc/pam.d
}

stage_shadow_pam() {             # BLFS: reinstall Shadow with PAM (same 4.20.2 source as LFS 8.30)
  unpack shadow shadow-4.20.2.tar.xz
  find man -name Makefile.in -exec sed -i 's/getspnam\.3 / /' {} \;
  find man -name Makefile.in -exec sed -i 's/passwd\.5 / /'   {} \;
  sed -e 's:#ENCRYPT_METHOD SHA512:ENCRYPT_METHOD YESCRYPT:' \
      -e 's:/var/spool/mail:/var/mail:'                      \
      -e '/PATH=/{s@/sbin:@@;s@/bin:@@}'                     \
      -i etc/login.defs
  ./configure --sysconfdir=/etc   \
              --disable-static    \
              --with-libpam       \
              --without-libbsd    \
              --disable-logind    \
              --with-{b,yes}crypt \
              --with-group-name-max-length=32
  make
  make exec_prefix=/usr pamddir= install
  make -C man install-man
  # PAM must really be linked in
  ldd /usr/bin/login | grep -q libpam.so || { echo "login is not linked with libpam" >&2; exit 1; }
  ldd /usr/bin/passwd | grep -q libpam.so || { echo "passwd is not linked with libpam" >&2; exit 1; }
  # the account database stays as it was: root locked, no passwords set here
  passwd -S root | grep -q ' L ' || { echo "root is not locked" >&2; exit 1; }
}

stage_pam_config() {             # BLFS "Configuring Linux-PAM" and "Configuring Linux-PAM to Work with Shadow"
  install -v -m644 /etc/login.defs /etc/login.defs.orig
  for FUNCTION in FAIL_DELAY FAILLOG_ENAB LASTLOG_ENAB MAIL_CHECK_ENAB OBSCURE_CHECKS_ENAB PORTTIME_CHECKS_ENAB \
                  QUOTAS_ENAB CONSOLE MOTD_FILE FTMP_FILE NOLOGINS_FILE ENV_HZ PASS_MIN_LEN SU_WHEEL_ONLY \
                  PASS_CHANGE_TRIES PASS_ALWAYS_WARN CHFN_AUTH ENCRYPT_METHOD ENVIRON_FILE; do
    sed -i "s/^${FUNCTION}/# &/" /etc/login.defs
  done
  install -vdm755 /etc/pam.d
  cat > /etc/pam.d/system-account <<"EOT"
# Begin /etc/pam.d/system-account
account   required    pam_unix.so
# End /etc/pam.d/system-account
EOT
  # No "nullok": an account with an empty password cannot log in.
  cat > /etc/pam.d/system-auth <<"EOT"
# Begin /etc/pam.d/system-auth
auth      required    pam_unix.so
# End /etc/pam.d/system-auth
EOT
  cat > /etc/pam.d/system-session <<"EOT"
# Begin /etc/pam.d/system-session
session   required    pam_unix.so
# End /etc/pam.d/system-session
EOT
  cat > /etc/pam.d/system-password <<"EOT"
# Begin /etc/pam.d/system-password
# yescrypt hashes, shadow passwords, reuse the password typed before. No "nullok".
password  required    pam_unix.so       yescrypt shadow try_first_pass
# End /etc/pam.d/system-password
EOT
  cat > /etc/pam.d/other <<"EOT"
# Begin /etc/pam.d/other
# Programs without their own PAM file are refused.
auth        required        pam_warn.so
auth        required        pam_deny.so
account     required        pam_warn.so
account     required        pam_deny.so
password    required        pam_warn.so
password    required        pam_deny.so
session     required        pam_warn.so
session     required        pam_deny.so
# End /etc/pam.d/other
EOT
  cat > /etc/pam.d/login <<"EOT"
# Begin /etc/pam.d/login
auth      optional    pam_faildelay.so  delay=3000000
auth      requisite   pam_nologin.so
auth      include     system-auth
account   required    pam_access.so
account   include     system-account
session   required    pam_env.so
session   required    pam_limits.so
session   include     system-session
password  include     system-password
# End /etc/pam.d/login
EOT
  cat > /etc/pam.d/passwd <<"EOT"
# Begin /etc/pam.d/passwd
password  include     system-password
# End /etc/pam.d/passwd
EOT
  cat > /etc/pam.d/su <<"EOT"
# Begin /etc/pam.d/su
auth      sufficient  pam_rootok.so
auth      include     system-auth
account   include     system-account
session   required    pam_env.so
session   include     system-session
# End /etc/pam.d/su
EOT
  cat > /etc/pam.d/chpasswd <<"EOT"
# Begin /etc/pam.d/chpasswd
auth      sufficient  pam_rootok.so
auth      include     system-auth
account   include     system-account
password  include     system-password
# End /etc/pam.d/chpasswd
EOT
  sed -e s/chpasswd/newusers/ /etc/pam.d/chpasswd > /etc/pam.d/newusers
  cat > /etc/pam.d/chage <<"EOT"
# Begin /etc/pam.d/chage
auth      sufficient  pam_rootok.so
auth      include     system-auth
account   include     system-account
# End /etc/pam.d/chage
EOT
  for PROGRAM in chfn chgpasswd chsh groupadd groupdel groupmems groupmod useradd userdel usermod; do
    install -v -m644 /etc/pam.d/chage /etc/pam.d/${PROGRAM}
    sed -i "s/chage/$PROGRAM/" /etc/pam.d/${PROGRAM}
  done
  if [ -f /etc/login.access ]; then mv -v /etc/login.access{,.NOUSE}; fi
  if [ -f /etc/limits ]; then mv -v /etc/limits{,.NOUSE}; fi
  # smaller files: strip the new libraries and modules
  find /usr/lib/security -name '*.so' -type f -exec strip --strip-unneeded {} +
  for lib in /usr/lib/libpam.so.*.* /usr/lib/libpamc.so.*.* /usr/lib/libpam_misc.so.*.*; do
    [ -f "$lib" ] && strip --strip-unneeded "$lib"
  done
  return 0
}
