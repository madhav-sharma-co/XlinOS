# shellcheck shell=bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Fetch, check and unpack the sources of one X7 step. Source this file; LFS and here must be set.
#   x7_fetch STEP DOWNLOAD_DIR  -> $LFS/build/STEP/NAME for each line of STEP-sources.list
x7_fetch() {
  local step want name hash path file
  : "${here:?}"
  want=$1
  while read -r step name hash path; do
    [ "$step" = "$want" ] || continue
    file=$2/${path##*/}
    curl --fail --silent --show-error --location --proto '=https' --retry 4 --retry-all-errors \
      -o "$file" "https://archive.ubuntu.com/ubuntu/pool/$path"
    echo "$hash  $file" | sha512sum -c -
    sudo install -d "$LFS/build/$want/$name"
    if [ "$name" = llvm ]; then
      # the test suites are not built and are most of the size
      sudo tar -xf "$file" -C "$LFS/build/$want/$name" --strip-components=1 --no-same-owner \
        --exclude='*/test/*' --exclude='*/unittests/*'
    else
      sudo tar -xf "$file" -C "$LFS/build/$want/$name" --strip-components=1 --no-same-owner
    fi
    rm -f "$file"
  done < <(grep -v '^#' "$here/$want-sources.list")
}
