#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# XlinOS base, step X4f: downloading over HTTPS. Installs the Mozilla root certificates and builds libpsl, nghttp2
# (HTTP/2) and curl in the chroot. Run on top of the X4e result:
#   LFS=/dir/with/the/X4e/result  base/build-x4f.sh        (normal user with sudo)
# Every source is downloaded over HTTPS and checked against a pinned SHA-256 before it is used. The archives' MD5 sums
# equal those printed in the BLFS 13.1 book. The certificate list is certdata.txt of NSS 3.135 (Mozilla's mirror on
# GitHub, pinned by tag and commit), turned into a bundle of server-authentication roots by curl's own mk-ca-bundle.pl.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
: "${LFS:?LFS must be set}"
[ "$(id -u)" != 0 ] || { echo "run as a normal user with sudo, not as root" >&2; exit 1; }
grep -q '^x4e=complete' "$LFS/.xlinos-x3b/BUILD-INFO" 2>/dev/null || { echo "X4e result not found in $LFS" >&2; exit 1; }
# shellcheck source=base/scripts/chroot-host.sh
source "$here/scripts/chroot-host.sh"

nss_commit=08b07f30e0c1263a68c4206a1d4a8480c77b6513
tmp=$(mktemp -d)
trap 'umount_kernfs; sudo rm -rf "$LFS/build/x4f"; rm -rf "$tmp"' EXIT

get() {  # get FILE SHA256 URL
  curl --fail --location --proto '=https' --retry 4 --retry-all-errors -o "$tmp/$1" "$3"
  echo "$2  $tmp/$1" | sha256sum -c -
}
# the certificate list comes over git (the raw-file address does not serve it): the pinned tag must still be at the
# pinned commit, and the file must still have the pinned checksum
git clone -q --depth 1 --branch NSS_3_135_RTM --filter=blob:none --no-checkout https://github.com/nss-dev/nss "$tmp/nss"
[ "$(git -C "$tmp/nss" rev-parse 'HEAD^{commit}')" = "$nss_commit" ] || { echo "the NSS tag moved" >&2; exit 1; }
git -C "$tmp/nss" show "$nss_commit:lib/ckfw/builtins/certdata.txt" >"$tmp/certdata.txt"
echo "6d177e33ab54b338edfee24dc3868585833636716a320a725137ab4a15927292  $tmp/certdata.txt" | sha256sum -c -
get libpsl.tar.gz 93941f85a1e7bd593fa94f299233cb5dfc91cd144fd9a78a6ceb75001c5b03be \
  https://github.com/rockdaboot/libpsl/releases/download/0.23.3/libpsl-0.23.3.tar.gz
get nghttp2.tar.xz e05cb1388eaca3830aded4ccf20044b6e1ac1a61411dcca11b0437c4285c8bc2 \
  https://github.com/nghttp2/nghttp2/releases/download/v1.70.0/nghttp2-1.70.0.tar.xz
get curl.tar.xz aa1b66a70eace83dc624508745646c08ae561de512ab403adffb93ac87fc72e6 \
  https://github.com/curl/curl/releases/download/curl-8_21_0/curl-8.21.0.tar.xz

sudo install -d "$LFS/build/x4f/certs"
for f in libpsl.tar.gz nghttp2.tar.xz curl.tar.xz; do
  sudo tar -xf "$tmp/$f" -C "$LFS/build/x4f" --no-same-owner
done
sudo cp "$tmp/certdata.txt" "$LFS/build/x4f/certs/"
mount_kernfs
# libpsl: the list is built in; no run-time IDN conversion (that would need libidn2 and libunistring)
run_in_chroot -euc 'cd /build/x4f/libpsl-0.23.3
  meson setup build --prefix=/usr --libdir=lib --buildtype=release -Druntime=no -Dtests=false
  ninja -C build install'
run_in_chroot -euc 'cd /build/x4f/nghttp2-1.70.0
  ./configure --prefix=/usr --disable-static --enable-lib-only --docdir=/usr/share/doc/nghttp2-1.70.0
  make
  make install'
# one bundle file for everything: curl is told where it is, OpenSSL (and so Python) finds it as /etc/ssl/cert.pem
# shellcheck disable=SC2016  # $(...) is for the shell in the chroot
run_in_chroot -euc 'cd /build/x4f/certs
  perl ../curl-8.21.0/scripts/mk-ca-bundle.pl -n ca-certificates.crt
  [ "$(grep -c "BEGIN CERTIFICATE" ca-certificates.crt)" -ge 100 ]
  install -Dm644 ca-certificates.crt /etc/ssl/certs/ca-certificates.crt
  ln -sfn certs/ca-certificates.crt /etc/ssl/cert.pem'
run_in_chroot -euc 'cd /build/x4f/curl-8.21.0
  ./configure --prefix=/usr --disable-static --with-openssl --with-nghttp2 --with-libpsl --disable-ldap \
    --disable-ldaps --without-ca-path --with-ca-bundle=/etc/ssl/certs/ca-certificates.crt
  make
  make install
  ldconfig'
# shellcheck disable=SC2016
run_in_chroot -euc 'v=$(curl --version); echo "$v"
  case $v in *nghttp2/*) ;; *) echo "curl has no HTTP/2" >&2; exit 1;; esac
  case $v in *libpsl/*) ;; *) echo "curl has no public suffix list" >&2; exit 1;; esac
  python3 -c "import ssl,sys; n=len(ssl.create_default_context().get_ca_certs()); print(n, \"roots\"); sys.exit(n < 100)"'
echo "x4f=complete" | sudo tee -a "$LFS/.xlinos-x3b/BUILD-INFO" >/dev/null
echo "X4F COMPLETE"
