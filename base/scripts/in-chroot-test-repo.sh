#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# TEST DISKS ONLY, run by add-test-repo.sh inside an installed test disk: makes a signed package "xpm-hello" in a
# local repository "xlintest", trusts the throwaway signing key in the system keyring and lists the repository in
# /etc/xpm.conf. The secret key is deleted again before this ends.
set -Eeuo pipefail
[ -e /tmp/xlinos-test-disk ] || { echo "not a disk marked for testing; refusing" >&2; exit 1; }
trap 'echo "XLINOS-REPO: FAIL at line $LINENO: $BASH_COMMAND" >&2' ERR
repo=/var/lib/xlinos-testrepo
work=$(mktemp -d /tmp/xr.XXXXXX); chmod 755 "$work"
finish() {
  gpgconf --homedir "$work/build-keys" --kill all >/dev/null 2>&1 || true
  gpgconf --homedir /etc/xpm.d/gnupg --kill all >/dev/null 2>&1 || true
  userdel xpmtest >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap finish EXIT

useradd -M -d /nonexistent xpmtest
mkdir -p "$work/home" "$work/build-keys" "$work/pkg" "$work/repo"
chown xpmtest "$work/home" "$work/build-keys" "$work/pkg" "$work/repo"; chmod 700 "$work/build-keys"
# the base has no setpriv or runuser; su as root needs no password. %q keeps every argument whole.
asb() {
  local command
  command=$(printf '%q ' env HOME="$work/home" TMPDIR="$work/home" GNUPGHOME="$work/build-keys" PATH="$PATH" "$@")
  su -s /bin/bash -c "$command" xpmtest
}
signer="XlinOS boot test signer <boot-test@example.invalid>"
asb gpg --batch --quiet --pinentry-mode loopback --passphrase '' --quick-generate-key "$signer" ed25519 sign never
key=$(asb gpg --batch --list-keys --with-colons "$signer" | awk -F: '/^fpr/ {print $10; exit}')
[ -n "$key" ]
asb gpg --batch --armor --export "$key" >"$work/test.asc"

cat >"$work/pkg/XBUILD" <<'B'
pkgname=xpm-hello
pkgver=1.0
pkgrel=1
pkgdesc="Test package for the XlinOS package manager"
arch=('any')
license=('MIT')
package() {
	install -d "$pkgdir/usr/share/xpm-hello"
	echo "hello from a signed package" > "$pkgdir/usr/share/xpm-hello/marker"
}
B
chown xpmtest "$work/pkg/XBUILD"
asb bash -c "cd '$work/pkg' && xpm-build --sign --key '$key'"
asb bash -c "cp '$work'/pkg/xpm-hello-1.0-1-any.xpkg.tar.* '$work/repo/'"
made=("$work"/repo/xpm-hello-1.0-1-any.xpkg.tar.*.sig)
pkg=${made[0]%.sig}
[ -f "${made[0]}" ] && [ -f "$pkg" ]
asb repo-add --include-sigs --sign --key "$key" "$work/repo/xlintest.db.tar.gz" "$pkg"
install -d -m 755 "$repo"
cp -a "$work"/repo/. "$repo"/
chown -R root:root "$repo"
chmod -R u=rwX,go=rX "$repo"

xpm-key --init
xpm-key --add "$work/test.asc"
xpm-key --lsign-key "$key"
printf '\n[xlintest]\nServer = file://%s\n' "$repo" >>/etc/xpm.conf
echo "XLINOS-REPO: the test repository is ready"
