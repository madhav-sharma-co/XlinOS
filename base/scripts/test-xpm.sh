#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Package manager test with the INSTALLED xpm and the SHIPPED configuration. Uses only throwaway keys made here.
# A signed package installs from a signed repository and can be removed; unsigned, altered and unknown-key
# packages and an unsigned repository database are refused and install nothing.
#   test-xpm.sh [CONFIG]      (as root, in a throwaway tree: it creates the user xpmtest)
set -Eeuo pipefail
trap 'echo "XLINOS-XPM: FAIL stopped at line $LINENO: $BASH_COMMAND" >&2' ERR
conf=${1:-/etc/xpm.conf}
work=$(mktemp -d /tmp/xt.XXXXXX); chmod 755 "$work"
pass=0; fail=0
ok()  { echo "XLINOS-XPM: PASS $*"; pass=$((pass+1)); }
bad() { echo "XLINOS-XPM: FAIL $*"; fail=$((fail+1)); }
finish() {
  for home in "$work/build-keys" "$work/keys"; do gpgconf --homedir "$home" --kill all >/dev/null 2>&1 || true; done
  rm -rf "$work"
}
trap finish EXIT

id xpmtest >/dev/null 2>&1 || useradd -M -d /nonexistent xpmtest
mkdir -p "$work/home" "$work/build-keys" "$work/pkg" "$work/repo" "$work/keys"
chown xpmtest "$work/home" "$work/build-keys" "$work/pkg"; chmod 700 "$work/build-keys"; chmod 755 "$work/keys"
# the base has no setpriv or runuser; su as root needs no password. %q keeps every argument whole.
asb() {
  local command
  command=$(printf '%q ' env HOME="$work/home" TMPDIR="$work/home" GNUPGHOME="$work/build-keys" PATH="$PATH" \
    LD_LIBRARY_PATH="${LD_LIBRARY_PATH:-}" "$@")
  su -s /bin/bash -c "$command" xpmtest
}

gen() {
  asb gpg --batch --quiet --pinentry-mode loopback --passphrase '' --quick-generate-key "$1" ed25519 sign never >"$work/gen.out" 2>&1 ||
    { sed 's/^/    /' "$work/gen.out" >&2; return 1; }
  asb gpg --batch --list-keys --with-colons "$1" | awk -F: '/^fpr/ {print $10; exit}'
}
trusted=$(gen "xpm test signer <test-signer@example.invalid>")
other=$(gen "xpm other signer <other-signer@example.invalid>")
[ -n "$trusted" ] && [ -n "$other" ]
asb gpg --batch --armor --export "$trusted" >"$work/trusted.asc"

# the system keyring of this test: a local key made by xpm-key, which vouches for the one trusted signer
keyring() { xpm-key --config "$conf" --gpgdir "$work/keys" "$@" >"$work/key.out" 2>&1 || { sed 's/^/    /' "$work/key.out"; return 1; }; }
keyring --init
keyring --add "$work/trusted.asc"
keyring --lsign-key "$trusted"
ok "keyring made, with one trusted throwaway signer"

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
chown -R xpmtest "$work/pkg"
build() {  # build KEY: package and signature in $work/pkg
  asb bash -c "cd '$work/pkg' && rm -f ./*.xpkg.tar.* && xpm-build -f --sign --key '$1'" >"$work/build.out" 2>&1 ||
    { sed 's/^/    /' "$work/build.out"; return 1; }
  local made
  made=("$work/pkg"/xpm-hello-1.0-1-any.xpkg.tar.*.sig)
  [ -f "${made[0]}" ]
  pkg=${made[0]##*/}; pkg=${pkg%.sig}
  [ -f "$work/pkg/$pkg" ]
}
build "$trusted"
ok "xpm-build made and signed $pkg"
cp "$work/pkg/$pkg" "$work/pkg/$pkg.sig" "$work/repo/"
chown -R xpmtest "$work/repo"
asb repo-add --include-sigs --sign --key "$trusted" "$work/repo/xlintest.db.tar.gz" "$work/repo/$pkg" >"$work/repo.out" 2>&1 ||
  { sed 's/^/    /' "$work/repo.out"; exit 1; }
# variants to install directly from a file
cp "$work/pkg/$pkg" "$work/unsigned.xpkg.tar"
cp "$work/pkg/$pkg" "$work/altered.xpkg.tar"; cp "$work/pkg/$pkg.sig" "$work/altered.xpkg.tar.sig"
printf x >>"$work/altered.xpkg.tar"
build "$other"
cp "$work/pkg/$pkg" "$work/unknown.xpkg.tar"; cp "$work/pkg/$pkg.sig" "$work/unknown.xpkg.tar.sig"

# the shipped configuration plus the test repository
sed '$a\
\
[xlintest]\
Server = file://'"$work/repo" "$conf" >"$work/xpm.conf"
fresh() {  # fresh NAME: an empty root to install into
  root=$work/root-$1
  mkdir -p "$root/var/lib/xpm" "$root/var/cache/xpm/pkg" "$root/hooks"
  args=(--config "$work/xpm.conf" --root "$root" --dbpath "$root/var/lib/xpm" --cachedir "$root/var/cache/xpm/pkg"
        --gpgdir "$work/keys" --logfile "$root/xpm.log" --hookdir "$root/hooks" --noconfirm)
}
installed() { [ -e "$root/usr/share/xpm-hello/marker" ]; }
x() { timeout 120 xpm "${args[@]}" "$@" >"$work/x.out" 2>&1; }
show() { sed 's/^/    /' "$work/x.out"; }

fresh repo
if x -Sy && x -Ss xpm-hello && grep -q 'xlintest/xpm-hello' "$work/x.out"; then ok "the repository is read and searched"
else bad "repository sync or search"; show; fi
if x -S xpm-hello && installed; then ok "a signed package installs from the repository"; else bad "install from the repository"; show; fi
if x -Qkk xpm-hello && grep -q '0 altered files' "$work/x.out"; then ok "its files match the package"; else bad "file check"; show; fi
if x -R xpm-hello && ! installed; then ok "it can be removed"; else bad "remove"; show; fi

refused() {  # refused NAME FILE MESSAGE
  fresh "$1"
  if x -U "$2"; then bad "the $1 package was installed"; show
  elif ! installed && grep -q -- "$3" "$work/x.out"; then ok "the $1 package is refused ($3)"
  else bad "the $1 package: unexpected result"; show; fi
}
refused unsigned "$work/unsigned.xpkg.tar" "missing required signature"
refused altered "$work/altered.xpkg.tar" "invalid or corrupted package"
refused unknown-key "$work/unknown.xpkg.tar" "required key missing from keyring"

# a repository whose database carries no signature
fresh unsigned-db
mv "$work/repo/xlintest.db.sig" "$work/db.sig"
if ! x -Sy || ! x -S xpm-hello; then
  if ! installed && grep -q 'xlintest.db.sig' "$work/x.out"; then ok "a repository with an unsigned database is refused"
  else bad "unsigned database: unexpected result"; show; fi
else bad "unsigned database accepted"; show; fi
mv "$work/db.sig" "$work/repo/xlintest.db.sig"

# the same for a package that was altered inside the repository after it was signed
printf x >>"$work/repo/$pkg"
fresh tampered-repo
if x -Sy && ! x -S xpm-hello && ! installed; then ok "a package altered in the repository is refused"
else bad "altered repository package"; show; fi

echo "XLINOS-XPM: DONE failures=$fail ($pass passed)"
[ "$fail" = 0 ]
