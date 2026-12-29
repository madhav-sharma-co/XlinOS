#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# XlinOS base, step X4i: hardening. Run on top of the X4h result:
#   LFS=/dir/with/the/X4h/result  base/build-x4i.sh        (normal user with sudo)
#  * su and login refuse the credential accounts (sur, sus-NAME) before asking for a password. Their passwords are
#    only checked by xlin-privd, which locks them after 3 or 5 wrong tries; through su there was no such limit.
#  * 5 wrong sign-in passwords lock an ordinary account for 10 minutes (image/system-auth)
#  * new home directories are private (0700), and /etc/shells lists the shells
#  * the computer does not answer LLMNR or multicast DNS, and ordinary users cannot read the kernel log
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${LFS:?LFS must be set}"
[ "$(id -u)" != 0 ] || { echo "run as a normal user with sudo, not as root" >&2; exit 1; }
grep -q '^x4h=complete' "$LFS/.xlinos-x3b/BUILD-INFO" 2>/dev/null || { echo "X4h result not found in $LFS" >&2; exit 1; }
[ -e "$LFS/usr/lib/security/pam_succeed_if.so" ] || { echo "pam_succeed_if.so is missing" >&2; exit 1; }

for service in su login; do
  file=$LFS/etc/pam.d/$service
  grep -qE '^auth +include +system-auth$' "$file" || { echo "unexpected $file" >&2; exit 1; }
  # "requisite": fail at once, before any password is asked for or checked
  sudo sed -i -E 's/^auth +include +system-auth$/auth      requisite   pam_succeed_if.so quiet user != sur\
auth      requisite   pam_succeed_if.so quiet user !~ sus-*\
&/' "$file"
  [ "$(grep -c pam_succeed_if "$file")" = 2 ] || { echo "$file was not changed as expected" >&2; exit 1; }
done

[ -e "$LFS/usr/lib/security/pam_faillock.so" ] || { echo "pam_faillock.so is missing" >&2; exit 1; }
# only replace the file X4a wrote: one line, pam_unix
[ "$(grep -E '^[a-z]' "$LFS/etc/pam.d/system-auth" | tr -s ' ')" = "auth required pam_unix.so" ] ||
  { echo "unexpected $LFS/etc/pam.d/system-auth" >&2; exit 1; }
sudo install -m644 "$here/image/system-auth" "$LFS/etc/pam.d/system-auth"

sudo sed -i -E '/^#? *HOME_MODE/d' "$LFS/etc/login.defs"
echo 'HOME_MODE 0700' | sudo tee -a "$LFS/etc/login.defs" >/dev/null

# the list of login shells was only written into the X3b-3 test image; without it bash is not a known shell
printf '%s\n' /bin/sh /bin/bash | sudo tee "$LFS/etc/shells" >/dev/null
sudo chmod 644 "$LFS/etc/shells"

sudo install -Dm644 "$here/image/60-xlinos-hardening.conf" "$LFS/etc/sysctl.d/60-xlinos-hardening.conf"
sudo install -Dm644 "$here/image/resolved-xlinos.conf" "$LFS/etc/systemd/resolved.conf.d/xlinos.conf"
echo "x4i=complete" | sudo tee -a "$LFS/.xlinos-x3b/BUILD-INFO" >/dev/null
echo "X4I COMPLETE"
