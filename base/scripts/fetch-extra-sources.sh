#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Download and verify the sources listed in base/x4a-extra-sources.txt into $LFS/sources.
# MD5 is always checked; SHA-256 too when the list has one (a mismatch is a hard failure). A missing SHA-256 is
# printed as "UNPINNED" so a maintainer can pin it. TLS verification stays on.
set -euo pipefail
base=$(cd "$(dirname "$0")/.." && pwd)
: "${LFS:?LFS must be set}"
src=$LFS/sources; mkdir -p "$src"
unpinned=0
while read -r name url md5 sha _; do
  case "${name:-}" in ''|'#'*) continue;; esac
  if [ ! -s "$src/$name" ]; then
    echo "fetch $name"
    curl --fail --location --proto '=https' --tlsv1.2 --retry 4 --retry-delay 5 -sS -o "$src/$name.part" "$url"
    mv "$src/$name.part" "$src/$name"
  fi
  got=$(md5sum "$src/$name" | awk '{print $1}')
  [ "$got" = "$md5" ] || { echo "MD5 MISMATCH $name: got $got want $md5" >&2; exit 1; }
  gotsha=$(sha256sum "$src/$name" | awk '{print $1}')
  if [ -n "${sha:-}" ]; then
    [ "$gotsha" = "$sha" ] || { echo "SHA-256 MISMATCH $name: got $gotsha pinned $sha" >&2; exit 1; }
    echo "ok  $name (md5 + pinned sha256)"
  else
    unpinned=$((unpinned + 1)); echo "ok  $name (md5 only; sha256 UNPINNED: $gotsha)"
  fi
done < "$base/x4a-extra-sources.txt"
if [ "$unpinned" -gt 0 ] && [ "${XLINOS_REQUIRE_PINNED:-0}" = 1 ]; then echo "XLINOS_REQUIRE_PINNED=1: failing" >&2; exit 1; fi
