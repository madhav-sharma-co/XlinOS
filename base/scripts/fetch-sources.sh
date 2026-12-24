#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Download and verify the pinned LFS 13.1 (systemd) sources.
#   fetch-sources.sh [--all | --list FILE | NAME...]   default: the X3a list (base/x3a-sources.list)
# Verification:
#   * MD5 from upstream/lfs-13.1-systemd.md5sums (what LFS publishes; weak, always checked).
#   * SHA-256 from base/sources.sha256 when an entry exists (mismatch = hard failure).
#     Entries missing there are "unpinned": the SHA-256 seen now is written to
#     $LFS/sources/sources.sha256.generated so a maintainer can review and commit it.
#     XLINOS_REQUIRE_PINNED=1 turns "unpinned" into a failure.
set -euo pipefail
base=$(cd "$(dirname "$0")/.." && pwd)
: "${LFS:?LFS must be set}"
src=$LFS/sources
mkdir -p "$src"
md5s=$base/upstream/lfs-13.1-systemd.md5sums
urls=$base/upstream/lfs-13.1-systemd.urls
pins=$base/sources.sha256

if [ "${1:-}" = "--all" ]; then
  mapfile -t names < <(awk '{print $2}' "$md5s")
elif [ "${1:-}" = "--list" ]; then
  mapfile -t names < <(grep -vE '^\s*(#|$)' "$2")
elif [ $# -gt 0 ]; then
  names=("$@")
else
  mapfile -t names < <(grep -vE '^\s*(#|$)' "$base/x3a-sources.list")
fi

download() {
  local n=$1 url=$2 got=0 attempt alt
  echo "fetch $n"
  # ftpmirror.gnu.org redirects to a random mirror; a mirror with a broken certificate makes
  # curl fail (TLS verification stays ON). Retry (new random mirror each time), then fall
  # back to the canonical ftp.gnu.org. The MD5 (and pinned SHA-256) check still applies.
  for attempt in 1 2 3 4 5; do
    if curl -fL --retry 3 --retry-delay 5 -sS -o "$src/$n.part" "$url"; then got=1; break; fi
    echo "  attempt $attempt failed for $n" >&2
    sleep 3
  done
  if [ "$got" = 0 ]; then
    case "$url" in
      https://ftpmirror.gnu.org/*)
        alt="https://ftp.gnu.org/gnu/${url#https://ftpmirror.gnu.org/}"
        echo "  falling back to $alt" >&2
        curl -fL --retry 3 --retry-delay 5 -sS -o "$src/$n.part" "$alt" && got=1 ;;
    esac
  fi
  [ "$got" = 1 ] || { echo "could not download $n" >&2; exit 1; }
  mv "$src/$n.part" "$src/$n"
}

gen=$src/sources.sha256.generated
: > "$gen"
unpinned=0
for n in "${names[@]}"; do
  want_md5=$(awk -v n="$n" '$2==n{print $1}' "$md5s")
  url=$({ grep -F "/$n" "$urls" || true; } | awk -v n="$n" -F/ '$NF==n{print; exit}')
  if [ -z "$want_md5" ] || [ -z "$url" ]; then echo "not in the pinned LFS lists: $n" >&2; exit 1; fi
  # A mirror sometimes serves wrong content (seen with ncurses). Download again (up to 4 tries)
  # when the MD5 does not match; the check itself is never weakened and the build still stops
  # if every try is wrong.
  ok=0
  # ncurses: the primary mirror sometimes answers the CI runners with a small wrong page (a different
  # MD5 every time, within a fraction of a second). Tries 3 and 4 use the GNU mirror of the same file;
  # the MD5 and SHA-256 checks decide, so a wrong mirror cannot slip anything in.
  for try in 1 2 3 4; do
    use=$url
    if [ "$try" -ge 3 ]; then
      case "$n" in ncurses-*.tar.gz) use="https://ftp.gnu.org/gnu/ncurses/$n" ;; esac
    fi
    [ -s "$src/$n" ] || download "$n" "$use"
    got_md5=$(md5sum "$src/$n" | awk '{print $1}')
    if [ "$got_md5" = "$want_md5" ]; then ok=1; break; fi
    echo "  MD5 mismatch for $n (try $try/4): got $got_md5 want $want_md5; downloading again" >&2
    rm -f "$src/$n"
    sleep $((try * 15))
  done
  [ "$ok" = 1 ] || { echo "MD5 MISMATCH $n after 4 downloads (last: $got_md5, want $want_md5)" >&2; exit 1; }
  got_sha=$(sha256sum "$src/$n" | awk '{print $1}')
  pinned=$(awk -v n="$n" '$2==n{print $1}' "$pins")
  if [ -n "$pinned" ]; then
    if [ "$pinned" != "$got_sha" ]; then echo "SHA-256 MISMATCH $n: got $got_sha pinned $pinned" >&2; exit 1; fi
    echo "ok  $n (md5 + pinned sha256)"
  else
    unpinned=$((unpinned + 1))
    echo "$got_sha  $n" >> "$gen"
    echo "ok  $n (md5 only; sha256 UNPINNED: $got_sha)"
  fi
done
if [ "$unpinned" -gt 0 ]; then
  echo "NOTE: $unpinned file(s) have no SHA-256 pin; see $gen"
  if [ "${XLINOS_REQUIRE_PINNED:-0}" = 1 ]; then echo "XLINOS_REQUIRE_PINNED=1: failing" >&2; exit 1; fi
fi
