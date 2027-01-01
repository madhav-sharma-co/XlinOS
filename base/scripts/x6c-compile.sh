#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Rebuilds systemd with sign-in (PAM) support, which could not be built in before Linux-PAM existed (step X6c).
# Runs inside the build chroot:  x6c-compile.sh SRC   (SRC/systemd holds the unpacked source)
# The options are those of the base's first systemd build, plus pam and pamconfdir.
set -euo pipefail
cd "$1/systemd"
sed -e 's/GROUP="render"/GROUP="video"/' -e 's/GROUP="sgx", //' -i rules.d/50-udev-default.rules.in
meson setup build --prefix=/usr --buildtype=release --wrap-mode=nodownload \
  -D default-dnssec=no -D firstboot=false -D install-tests=false -D ldconfig=false -D sysusers=false \
  -D rpmmacrosdir=no -D homed=disabled -D man=disabled -D mode=release -D pam=enabled -D pamconfdir=/etc/pam.d \
  -D dev-kvm-mode=0660 -D nobody-group=nogroup -D sysupdate=disabled -D ukify=disabled \
  -D docdir=/usr/share/doc/systemd-261.2
ninja -C build
# installing again must not switch any service on or off
cp -a /etc/systemd "$1/etc-systemd"
ninja -C build install
rm -rf /etc/systemd
cp -a "$1/etc-systemd" /etc/systemd

# give every sign-in a session of its own (Beyond Linux From Scratch's settings)
if ! grep -q pam_systemd /etc/pam.d/system-session; then
  cat >>/etc/pam.d/system-session <<'P'
# a login session: the runtime folder, and the screen and keyboard for whoever sits at them
session   required    pam_loginuid.so
session   optional    pam_systemd.so
P
fi
cat >/etc/pam.d/systemd-user <<'P'
# Begin /etc/pam.d/systemd-user
account   required    pam_access.so
account   include     system-account
session   required    pam_env.so
session   required    pam_limits.so
session   required    pam_loginuid.so
session   optional    pam_keyinit.so force revoke
session   optional    pam_systemd.so
auth      required    pam_deny.so
password  required    pam_deny.so
# End /etc/pam.d/systemd-user
P
[ -f /usr/lib/security/pam_systemd.so ]
echo "X6C: systemd has sign-in support"
