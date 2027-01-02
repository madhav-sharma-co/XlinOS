#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds Plymouth, the program that shows a picture while the computer starts and stops, and gives it the XlinOS
# theme. Runs inside the build chroot:  x6d-compile.sh SRC
set -euo pipefail
src=$1
cd "$src"/plymouth-*/
meson setup build --prefix=/usr --sysconfdir=/etc --localstatedir=/var --libdir=lib --libexecdir=/usr/libexec \
  --buildtype=release --wrap-mode=nodownload -D pango=disabled -D freetype=disabled -D gtk=disabled \
  -D docs=false -D tracing=false -D release-file=/etc/os-release \
  -D logo=/usr/share/plymouth/themes/xlinos/watermark.png
ninja -C build
ninja -C build install
install -D -m644 COPYING /usr/share/licenses/plymouth/COPYING

# keep the XlinOS theme and the two plain text ones Plymouth falls back to; drop the other themes and their pictures
find /usr/share/plymouth/themes -mindepth 1 -maxdepth 1 ! -name text ! -name details -exec rm -rf {} +
rm -f /usr/share/plymouth/bizcom.png /etc/logrotate.d/bootlog
rm -f /usr/lib/plymouth/{fade-throbber,script,space-flares,tribar}.so

theme=/usr/share/plymouth/themes/xlinos
install -d -m755 "$theme"
install -m644 "$src"/splash/*.png "$src"/splash/xlinos.plymouth "$src"/splash/NOTICE "$theme/"
install -m644 "$src/splash/plymouthd.defaults" /usr/share/plymouth/plymouthd.defaults

# The picture is shown only when the boot entry says "splash": the installer adds that word to the normal entry of a
# computer with a screen, never to the recovery, serial console or installer entries.
for unit in plymouth-start.service plymouth-read-write.service plymouth-quit.service plymouth-quit-wait.service \
    plymouth-reboot.service plymouth-poweroff.service plymouth-halt.service plymouth-kexec.service \
    systemd-ask-password-plymouth.path; do
  [ -f "/usr/lib/systemd/system/$unit" ]
  install -d -m755 "/usr/lib/systemd/system/$unit.d"
  printf '[Unit]\nConditionKernelCommandLine=splash\n' >"/usr/lib/systemd/system/$unit.d/10-xlinos-splash.conf"
done
echo "X6D: power-on and power-off screen installed"
