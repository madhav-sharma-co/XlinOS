#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# XlinOS base, step X4c: the first-boot gate. Installs the first-boot setup program and its unit, and makes every
# login prompt (getty units) wait for it. Also installs the shell startup files (PATH and the XlinOS prompt).
# Run on top of the X4b result:
#   LFS=/dir/with/the/X4b/result  base/build-x4c.sh        (normal user with sudo)
# It creates NO account: the setup creates `sur` and the first administrator on the console at first boot.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${LFS:?LFS must be set}"
[ "$(id -u)" != 0 ] || { echo "run as a normal user with sudo, not as root" >&2; exit 1; }
grep -q '^x4b=complete' "$LFS/.xlinos-x3b/BUILD-INFO" 2>/dev/null || { echo "X4b result not found in $LFS" >&2; exit 1; }
sudo install -Dm755 "$here/image/xlin-firstboot" "$LFS/usr/lib/xlin/xlin-firstboot"
sudo install -Dm644 "$here/image/xlinos-firstboot.service" "$LFS/usr/lib/systemd/system/xlinos-firstboot.service"
sudo install -d "$LFS/etc/systemd/system/multi-user.target.wants"
sudo ln -sfn /usr/lib/systemd/system/xlinos-firstboot.service "$LFS/etc/systemd/system/multi-user.target.wants/xlinos-firstboot.service"
# every login prompt waits for the setup
for unit in getty@.service serial-getty@.service console-getty.service container-getty@.service; do
  sudo install -Dm644 "$here/image/xlinos-firstboot-gate.conf" "$LFS/etc/systemd/system/$unit.d/10-xlinos-firstboot.conf"
done
# shell startup files: without them /usr/sbin (ip, ...) is not in the PATH and there is no XlinOS prompt
sudo install -Dm644 "$here/image/profile" "$LFS/etc/profile"
sudo install -Dm644 "$here/image/xlinos-prompt.sh" "$LFS/etc/profile.d/xlinos-prompt.sh"
sudo install -Dm644 "$here/image/skel-bashrc" "$LFS/etc/skel/.bashrc"
sudo install -Dm644 "$here/image/skel-bash_profile" "$LFS/etc/skel/.bash_profile"
sudo install -d -m755 "$LFS/var/lib/xlinos"
[ ! -e "$LFS/var/lib/xlinos/firstboot-done" ] || { echo "the first-boot marker must not exist in the base" >&2; exit 1; }
! grep -qE '^(sur|sus-[^:]*):' "$LFS/etc/passwd" || { echo "unexpected credential account in the base" >&2; exit 1; }
echo "x4c=complete" | sudo tee -a "$LFS/.xlinos-x3b/BUILD-INFO" >/dev/null
echo "X4C COMPLETE"
