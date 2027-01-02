#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# XlinOS base, step X6b: the libraries that draw text, a font and XDE, the Xlin Desktop Environment: its window manager (xde,
# built from labwc), XlinOS's own wallpaper and status bar (xde-shell) and settings. Run on top of the X6a result:
#   LFS=/dir/with/the/X6a/result  base/build-x6b.sh        (normal user with sudo)
# The sources are the unchanged upstream archives from Ubuntu's package archive, checked against the checksum of
# the files that matched Ubuntu's signed index; the ready-made font is the DejaVu project's own release.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${LFS:?LFS must be set}"
[ "$(id -u)" != 0 ] || { echo "run as a normal user with sudo, not as root" >&2; exit 1; }
grep -q '^x6a=complete' "$LFS/.xlinos-x3b/BUILD-INFO" 2>/dev/null || { echo "X6a result not found in $LFS" >&2; exit 1; }
# shellcheck source=base/scripts/chroot-host.sh
source "$here/scripts/chroot-host.sh"

pool=https://archive.ubuntu.com/ubuntu/pool
tmp=$(mktemp -d)
trap 'umount_kernfs; sudo rm -rf "$LFS/build/x6b"; rm -rf "$tmp"' EXIT
get() {  # get NAME SHA512-or-SHA256 URL: download, check, unpack into $LFS/build/x6b/NAME
  local file=$tmp/${3##*/}
  curl --fail --location --proto '=https' --retry 4 --retry-all-errors -o "$file" "$3"
  if [ "${#2}" = 128 ]; then echo "$2  $file" | sha512sum -c -; else echo "$2  $file" | sha256sum -c -; fi
  sudo install -d "$LFS/build/x6b/$1"
  sudo tar -xf "$file" -C "$LFS/build/x6b/$1" --strip-components=1 --no-same-owner
}
get libxml2 d9a715e7306017d10034c009bb16fdbc17e91287c4d57b56ae2796c6d9484e9b67bfdf1c01d494089fc27ad7b947bc404ac0e5d70b43ca1231b44c2d9e64f346 "$pool/main/libx/libxml2/libxml2_2.15.4+dfsg.orig.tar.xz"
get glib 5ca18b4e89d0efef40d6921c33903cad242ac664e4125e8161fa7d0f0c9c65c9a7ff61d9e3ac3eb7b780b7e113392a87d12b402000f8af76b8050ddae26d0a01 "$pool/main/g/glib2.0/glib2.0_2.90.0.orig.tar.xz"
get libpng 2d753e764846a0a75a10f2a00c6f4ae23d2ae37237c69d59d5e619da3f143d59f4ea9ce29c1fb39435df1cef77877c83b042a2275934c353a6603061da2d2dd9 "$pool/main/libp/libpng1.6/libpng1.6_1.6.59.orig.tar.gz"
get freetype 86c66805f8b578e3ffb27f7d2b5eb60b26d37bcfea90a9d1718ef93c6d0a75982246724dde3d3507dbf5f6d4e67b615001121e5ba3f1ff08b7fe613a54088c4b "$pool/main/f/freetype/freetype_2.14.3+dfsg.orig.tar.xz"
get fontconfig 2a2df9b28cbb4952db7b2dab28ac969435afa7d162b6f888169a3908a41b4134bb9710fc08984fb8a30c39314fb813e1598f002e1efa207b5d5b19d37bed9d3c "$pool/main/f/fontconfig/fontconfig_2.17.1.orig.tar.gz"
get fribidi e3a56f36155f6813e3609473639fc533de742309f561c463012dc90b412a1ac7694b765d92669b2cbfaee973ca0e92fa5e926e68a1a078921f26ef17d82ab651 "$pool/main/f/fribidi/fribidi_1.0.16.orig.tar.xz"
get harfbuzz 2bb907d206edb93a9fb0856dc2e767d491f79f20cd8e8eeeb65f284f10b67ca9ae16b6a8e72ebbfedfeaa0199af7c12dbe675eb08b7c1fb61d2f5ca1fa406782 "$pool/main/h/harfbuzz/harfbuzz_12.3.2.orig.tar.xz"
get cairo 863679f817ed67dc2c916c035d740916e27e7e69c04fca63936e37d274e7f4c79848d16c8f7c481798864602e8847c489f698df89b785cbc576c925dbd513316 "$pool/main/c/cairo/cairo_1.18.4.orig.tar.xz"
get pango 5edf537653eee47aba5de53faac8d3906894069902fc4b301fc99daff5da3f35037ca14d75e21769ef0abcafb12a031e3ea8c02cafe967b678c11977f612485f "$pool/main/p/pango1.0/pango1.0_1.58.0.orig.tar.xz"
get labwc 1fa084af19e62fdbf66c52a289e90a0c8e6b0c5c123b08bf149392d2f35272a89a6ceb1a06180dff76917d471c6e8524c1b37e34ecb83b993aa936e7c8cf1e2b "$pool/universe/l/labwc/labwc_0.20.1.orig.tar.xz"
get fonts fa9ca4d13871dd122f61258a80d01751d603b4d3ee14095d65453b4e846e17d7 \
  https://github.com/dejavu-fonts/dejavu-fonts/releases/download/version_2_37/dejavu-fonts-ttf-2.37.tar.bz2

sudo cp -r "$here/../desktop/xde-shell" "$LFS/build/x6b/xde-shell"
sudo install -m755 "$here/scripts/x6b-compile.sh" "$LFS/build/x6b/compile.sh"
sudo install -m755 "$here/scripts/test-x6b.sh" "$LFS/build/x6b/test.sh"
mount_kernfs
run_in_chroot /build/x6b/compile.sh /build/x6b /usr /etc /var
sudo install -d -m755 "$LFS/etc/xdg/xde"
sudo install -m644 "$here"/image/desktop/* "$LFS/etc/xdg/xde/"
run_in_chroot -euc 'ldconfig
  /build/x6b/test.sh'
echo "x6b=complete" | sudo tee -a "$LFS/.xlinos-x3b/BUILD-INFO" >/dev/null
echo "X6B COMPLETE"
