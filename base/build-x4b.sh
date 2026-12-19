#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# XlinOS base, step X4b: put the Xlin CLI and the SUS/SUR helper into the X4a result.
#   LFS=/dir/with/the/X4a/result  BIN_DIR=/dir/with/xlin-and-xlin-privd  base/build-x4b.sh
# Run as a normal user with sudo. Installs the two release binaries (built by CI from this repository), the
# xlin-sus and xlin-sur PAM services, the xlin-privd socket and service, the tmpfiles rules and the xlin-admin
# group. It creates NO account: the `sur` account and the administrators are made by the installer and by the
# first-boot setup (X4c). Same files as the live image uses (profiles/x86_64/airootfs).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)
: "${LFS:?LFS must be set}"; : "${BIN_DIR:?BIN_DIR must be set}"
[ "$(id -u)" != 0 ] || { echo "run as a normal user with sudo, not as root" >&2; exit 1; }
grep -q '^x4a=complete' "$LFS/.xlinos-x3b/BUILD-INFO" 2>/dev/null || { echo "X4a result not found in $LFS" >&2; exit 1; }
[ -x "$BIN_DIR/xlin" ] && [ -x "$BIN_DIR/xlin-privd" ] || { echo "xlin and xlin-privd must be in $BIN_DIR" >&2; exit 1; }
air="$repo/profiles/x86_64/airootfs"

# Only libraries the base has may be needed (libpam comes from X4a).
for b in "$BIN_DIR/xlin" "$BIN_DIR/xlin-privd"; do
  readelf -d "$b" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' | while read -r lib; do
    found=$(find "$LFS/usr/lib" "$LFS/lib" -maxdepth 1 -name "$lib" 2>/dev/null | head -n1)
    [ -n "$found" ] || { echo "$b needs $lib, which the base does not have" >&2; exit 1; }
  done
done

sudo install -Dm755 "$BIN_DIR/xlin" "$LFS/usr/bin/xlin"
sudo install -Dm755 "$BIN_DIR/xlin-privd" "$LFS/usr/lib/xlin/xlin-privd"
sudo install -Dm644 "$air/etc/pam.d/xlin-sus" "$LFS/etc/pam.d/xlin-sus"
sudo install -Dm644 "$air/etc/pam.d/xlin-sur" "$LFS/etc/pam.d/xlin-sur"
sudo install -Dm644 "$air/usr/lib/systemd/system/xlin-privd.socket" "$LFS/usr/lib/systemd/system/xlin-privd.socket"
sudo install -Dm644 "$air/usr/lib/systemd/system/xlin-privd@.service" "$LFS/usr/lib/systemd/system/xlin-privd@.service"
sudo install -Dm644 "$air/usr/lib/tmpfiles.d/xlin.conf" "$LFS/usr/lib/tmpfiles.d/xlin.conf"
sudo install -d "$LFS/etc/systemd/system/sockets.target.wants"
sudo ln -sfn /usr/lib/systemd/system/xlin-privd.socket "$LFS/etc/systemd/system/sockets.target.wants/xlin-privd.socket"
# the administrators' group (a system group; members are added by the first-boot setup)
if ! grep -q '^xlin-admin:' "$LFS/etc/group"; then
  sudo chroot "$LFS" /usr/bin/env -i PATH=/usr/bin:/usr/sbin /usr/sbin/groupadd -r xlin-admin
fi
grep -q '^xlin-admin:' "$LFS/etc/group"
# no SUR or SUS credential exists yet
! grep -qE '^(sur|sus-[^:]*):' "$LFS/etc/passwd" || { echo "unexpected credential account in the base" >&2; exit 1; }
{
  echo "x4b=complete"
  echo "xlin_sha256=$(sha256sum "$BIN_DIR/xlin" | cut -d' ' -f1)"
  echo "xlin_privd_sha256=$(sha256sum "$BIN_DIR/xlin-privd" | cut -d' ' -f1)"
} | sudo tee -a "$LFS/.xlinos-x3b/BUILD-INFO" >/dev/null
echo "X4B COMPLETE"
