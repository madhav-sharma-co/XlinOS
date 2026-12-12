#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Verify the pinned pacman source against xpm/upstream.env and unpack it.
# Usage: verify-xpm-source.sh OUT_DIR   -> OUT_DIR/pacman-vX.Y.Z is the pristine source tree
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
out=${1:?output dir}
# shellcheck disable=SC1091
. "$ROOT/xpm/upstream.env"
archive="$ROOT/$PACMAN_TAR_XZ"
[ -s "$archive" ] || { echo "missing $archive" >&2; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
xz -dc "$archive" > "$tmp/pacman.tar"
actual=$(sha256sum "$tmp/pacman.tar" | cut -d' ' -f1)
echo "pacman tar sha256: $actual"
[ "$actual" = "$PACMAN_TAR_SHA256" ] || { echo "sha256 differs from xpm/upstream.env ($PACMAN_TAR_SHA256)" >&2; exit 1; }
commit=$(git get-tar-commit-id < "$tmp/pacman.tar")
[ "$commit" = "$PACMAN_COMMIT" ] || { echo "archive commit $commit differs from the pin ($PACMAN_COMMIT)" >&2; exit 1; }
mkdir -p "$out"
tar -xf "$tmp/pacman.tar" -C "$out"
[ -f "$out/pacman-$PACMAN_TAG/COPYING" ] || { echo "unexpected archive layout" >&2; exit 1; }
echo "pacman $PACMAN_VERSION source verified (commit $commit)"
