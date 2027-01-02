#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Checks of step X6d, inside the build chroot. The picture itself is checked on a booted machine (boot-screen.py).
set -euo pipefail
theme=/usr/share/plymouth/themes/xlinos
for f in /usr/sbin/plymouthd /usr/bin/plymouth /usr/lib/plymouth/two-step.so /usr/lib/plymouth/renderers/drm.so \
    "$theme"/{xlinos.plymouth,watermark.png,throbber-0001.png,entry.png,bullet.png,lock.png,NOTICE}; do
  [ -s "$f" ] || { echo "missing: $f" >&2; exit 1; }
done
for f in /usr/sbin/plymouthd /usr/lib/plymouth/two-step.so /usr/lib/plymouth/renderers/drm.so; do
  ! ldd "$f" | grep -q 'not found' || { echo "missing library for $f" >&2; ldd "$f" >&2; exit 1; }
done
grep -qx 'Theme=xlinos' /usr/share/plymouth/plymouthd.defaults
grep -qx 'ConditionKernelCommandLine=splash' /usr/lib/systemd/system/plymouth-start.service.d/10-xlinos-splash.conf
[ -e /usr/lib/systemd/system/sysinit.target.wants/plymouth-start.service ]
[ -e /usr/lib/systemd/system/poweroff.target.wants/plymouth-poweroff.service ]
[ -e /usr/lib/systemd/system/reboot.target.wants/plymouth-reboot.service ]
echo "X6D: checks passed"
