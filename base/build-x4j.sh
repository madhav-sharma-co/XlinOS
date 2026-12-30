#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# XlinOS base, step X4j: the package manager. Builds xpm with signature checking (GnuPG and GPGME), libarchive and
# fakeroot in the chroot. Run on top of the X4i result:
#   LFS=/dir/with/the/X4i/result  BIN_DIR=/dir/with/xpm-front  base/build-x4j.sh        (normal user with sudo)
# The libraries are the unchanged upstream archives from Ubuntu's package archive, checked against the SHA-256 of
# the files that matched Ubuntu's signed index. xpm comes from the commit pinned in pins/xpm.env.
# No XlinOS signing key or package repository exists yet, so xpm.conf has none.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${LFS:?LFS must be set}"; : "${BIN_DIR:?BIN_DIR must be set}"
[ -x "$BIN_DIR/xpm-front" ] || { echo "xpm-front must be in $BIN_DIR" >&2; exit 1; }
[ "$(id -u)" != 0 ] || { echo "run as a normal user with sudo, not as root" >&2; exit 1; }
grep -q '^x4i=complete' "$LFS/.xlinos-x3b/BUILD-INFO" 2>/dev/null || { echo "X4i result not found in $LFS" >&2; exit 1; }
# shellcheck source=base/scripts/chroot-host.sh
source "$here/scripts/chroot-host.sh"
XPM_REPOSITORY=$(sed -n 's/^XPM_REPOSITORY=//p' "$here/../pins/xpm.env")
XPM_COMMIT=$(sed -n 's/^XPM_COMMIT=//p' "$here/../pins/xpm.env")

pool=https://archive.ubuntu.com/ubuntu/pool/main
tmp=$(mktemp -d)
trap 'umount_kernfs; sudo rm -rf "$LFS/build/x4j"; rm -rf "$tmp"' EXIT
get() {  # get NAME SHA256 PATH: download, check, unpack into $LFS/build/x4j/NAME
  local file=$tmp/${3##*/}
  curl --fail --location --proto '=https' --retry 4 --retry-all-errors -o "$file" "$pool/$3"
  echo "$2  $file" | sha256sum -c -
  sudo install -d "$LFS/build/x4j/$1"
  sudo tar -xf "$file" -C "$LFS/build/x4j/$1" --strip-components=1 --no-same-owner
}
get libgpg-error 7a85413f2bc354f4f8aa832b718af122e48965e9e0eb9012ee659c13c6385c93 libg/libgpg-error/libgpg-error_1.61.orig.tar.bz2
get libgcrypt 7ce33c2492221a0436f96a8500215e9f3e3dcb5fd26a757cd415e7a843babd5e libg/libgcrypt20/libgcrypt20_1.12.2.orig.tar.bz2
get libassuan d2931cdad266e633510f9970e1a2f346055e351bb19f9b78912475b8074c36f6 liba/libassuan/libassuan_3.0.2.orig.tar.bz2
get libksba 296b9db9095749f2aa104202d7ab7fd09ad10710e00780a709c9754b1a1d9292 libk/libksba/libksba_1.8.0.orig.tar.bz2
get npth 8bd24b4f23a3065d6e5b26e98aba9ce783ea4fd781069c1b35d149694e90ca3e n/npth/npth_1.8.orig.tar.bz2
get gnupg dd17ab2e9a04fd79d39d853f599cbc852062ddb9ab52a4ddeb4176fd8b302964 g/gnupg2/gnupg2_2.4.9.orig.tar.bz2
get gpgme 0687a95b299871c4141f507c0f740de6b429c9ac067d0fa4e062e3264df5fb77 g/gpgme1.0/gpgme1.0_2.1.2.orig.tar.bz2
get libarchive 888c934f9d95648ecb9163dc8e23ab80a476ecb81a8f1154704a227b5b676dde liba/libarchive/libarchive_3.8.9.orig.tar.xz
get fakeroot 0822bd5a9f0cf19d2ba0546b88b0432d4d3d9917db62c57b74044ccadba06e49 f/fakeroot/fakeroot_2.1.4.orig.tar.xz

git clone --quiet "https://github.com/$XPM_REPOSITORY" "$tmp/xpm-source"
git -C "$tmp/xpm-source" checkout --quiet "$XPM_COMMIT"
[ "$(git -C "$tmp/xpm-source" rev-parse HEAD)" = "$XPM_COMMIT" ] || { echo "XPM commit mismatch" >&2; exit 1; }
sudo cp -r "$tmp/xpm-source/xpm/src" "$LFS/build/x4j/xpm"

sudo install -m755 "$here/scripts/x4j-compile.sh" "$LFS/build/x4j/compile.sh"
mount_kernfs
run_in_chroot /build/x4j/compile.sh /build/x4j /usr /etc /var
# the shipped configuration: signatures are required for packages and repository databases
sudo install -m644 "$here/image/xpm.conf" "$LFS/etc/xpm.conf"
sudo install -d -m755 "$LFS/var/lib/xpm" "$LFS/var/cache/xpm/pkg"
# /usr/bin/xpm is the XlinOS command (words such as "install", changes go through xlin-privd with SUR);
# the package manager itself moves aside and is what the command runs
sudo install -Dm755 "$LFS/usr/bin/xpm" "$LFS/usr/lib/xpm/xpm"
sudo install -m755 "$BIN_DIR/xpm-front" "$LFS/usr/bin/xpm"
run_in_chroot -euc 'ldconfig
  xpm help | grep -q "xpm install NAME"
  xpm --version
  xpm-conf SigLevel
  gpg --version | head -n1
  fakeroot -- id -u'
echo "x4j=complete" | sudo tee -a "$LFS/.xlinos-x3b/BUILD-INFO" >/dev/null
echo "X4J COMPLETE"
