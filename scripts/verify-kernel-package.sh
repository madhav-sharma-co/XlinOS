#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Verify a downloaded Xlin kernel package against kernel/xlin-pin.env and unpack it.
# Usage: verify-kernel-package.sh DOWNLOAD_DIR OUT_DIR   -> OUT_DIR/pkg is the unpacked package
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
dl=${1:?download dir}; out=${2:?output dir}
# shellcheck disable=SC1091
. "$ROOT/kernel/xlin-pin.env"
archive=$(find "$dl" -name 'xlin-*.tar.zst' | head -n 2)
[ "$(printf '%s\n' "$archive" | wc -l)" -eq 1 ] && [ -n "$archive" ] || { echo "expected exactly one xlin-*.tar.zst, found: ${archive:-none}" >&2; exit 1; }
sums="$archive.sha256"
[ -s "$sums" ] || { echo "missing $sums" >&2; exit 1; }
( cd "$(dirname "$archive")" && sha256sum -c "$(basename "$sums")" )
actual=$(sha256sum "$archive" | cut -d' ' -f1)
echo "package sha256: $actual"
if [ -n "${XLIN_PACKAGE_SHA256:-}" ]; then
	[ "$actual" = "$XLIN_PACKAGE_SHA256" ] || { echo "package sha256 differs from kernel/xlin-pin.env ($XLIN_PACKAGE_SHA256)" >&2; exit 1; }
	echo "package matches the pinned sha256"
else
	echo "NOTE: XLIN_PACKAGE_SHA256 is not pinned yet; pin the value above." >&2
fi
mkdir -p "$out/pkg"
tar --zstd -xf "$archive" -C "$out/pkg" --strip-components=1
( cd "$out/pkg" && sha256sum -c SHA256SUMS >/dev/null ) || { echo "inner SHA256SUMS check failed" >&2; exit 1; }
got=$(sed -n 's/^xlin_repository_commit=//p' "$out/pkg/SOURCE-PIN.txt")
[ "$got" = "$XLIN_COMMIT" ] || { echo "package was built from Xlin commit $got, pin says $XLIN_COMMIT" >&2; exit 1; }
echo "kernel package verified: $(sed -n 's/^xlin_kernel_release=//p' "$out/pkg/SOURCE-PIN.txt") from Xlin $got"
