#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# XlinOS base, step X4d: recovery key support (design S6). Installs the recovery program and its target and unit. Run on
# top of the X4c result:   LFS=/dir/with/the/X4c/result  base/build-x4d.sh        (normal user with sudo)
# The base holds NO recovery key: the installer makes one per install (xlin-recover --init) and stores only its hash.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${LFS:?LFS must be set}"
[ "$(id -u)" != 0 ] || { echo "run as a normal user with sudo, not as root" >&2; exit 1; }
grep -q '^x4c=complete' "$LFS/.xlinos-x3b/BUILD-INFO" 2>/dev/null || { echo "X4c result not found in $LFS" >&2; exit 1; }
python3 -m py_compile "$here/image/xlin-recover"
sudo install -Dm755 "$here/image/xlin-recover" "$LFS/usr/lib/xlin/xlin-recover"
sudo install -Dm644 "$here/image/xlinos-recovery.target" "$LFS/usr/lib/systemd/system/xlinos-recovery.target"
sudo install -Dm644 "$here/image/xlinos-recovery.service" "$LFS/usr/lib/systemd/system/xlinos-recovery.service"
sudo install -d "$LFS/usr/lib/systemd/system/xlinos-recovery.target.wants"
sudo ln -sfn ../xlinos-recovery.service "$LFS/usr/lib/systemd/system/xlinos-recovery.target.wants/xlinos-recovery.service"
[ ! -e "$LFS/etc/xlinos/recovery.hash" ] || { echo "a recovery key hash must not exist in the base" >&2; exit 1; }
# the program needs scrypt from the base's Python (hashlib)
sudo chroot "$LFS" /usr/bin/env -i PATH=/usr/bin:/usr/sbin python3 -c \
  'import hashlib,sys; hashlib.scrypt(b"x",salt=b"y"*16,n=2**15,r=8,p=1,maxmem=128*1024*1024,dklen=32); print("scrypt ok")'
echo "x4d=complete" | sudo tee -a "$LFS/.xlinos-x3b/BUILD-INFO" >/dev/null
echo "X4D COMPLETE"
