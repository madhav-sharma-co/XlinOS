#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Download the pinned Xlin release package (kernel/xlin-pin.env) into DOWNLOAD_DIR. HTTPS with TLS verification;
# the SHA-256 check happens in verify-kernel-package.sh.
# Usage: fetch-kernel-package.sh DOWNLOAD_DIR
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
dl=${1:?download dir}
# shellcheck disable=SC1091
. "$ROOT/kernel/xlin-pin.env"
base="https://github.com/$XLIN_REPOSITORY/releases/download/$XLIN_TAG"
mkdir -p "$dl"
for f in "$XLIN_PACKAGE_NAME" "$XLIN_PACKAGE_NAME.sha256"; do
	curl --fail --location --proto '=https' --tlsv1.2 --retry 4 --retry-delay 5 -sS -o "$dl/$f" "$base/$f"
done
ls -l "$dl"
