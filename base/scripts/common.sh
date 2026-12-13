# shellcheck shell=bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Shared environment and helpers for the XlinOS base build (X3a).
# Follows LFS 13.1 (systemd), chapter 4 "Final Preparations" and the
# "General Compilation Instructions". Source this file; do not execute it.

: "${LFS:?LFS must point at the target root directory}"
case "$LFS" in /|"") echo "refusing to use '$LFS' as LFS" >&2; return 1 2>/dev/null || exit 1;; esac
if [ "$(id -u)" = 0 ]; then
  echo "refusing to build as root (LFS warns that mistakes would install into the host)" >&2
  return 1 2>/dev/null || exit 1
fi

set +h
umask 022
export LC_ALL=POSIX
LFS_TGT="$(uname -m)-lfs-linux-gnu"
export LFS_TGT
PATH=/usr/bin
if [ ! -L /bin ]; then PATH=/bin:$PATH; fi
PATH=$LFS/tools/bin:$PATH
export PATH
export CONFIG_SITE=$LFS/usr/share/config.site
MAKEFLAGS=-j$(nproc)
export MAKEFLAGS

SRC=$LFS/sources
BUILD=$LFS/build
MARK=$LFS/.xlinos-x3a
mkdir -p "$SRC" "$BUILD" "$MARK/done"

# unpack NAME ARCHIVE : fresh build dir $BUILD/NAME holding the source tree, and cd into it.
unpack() {
  local name=$1 archive=$2
  rm -rf "${BUILD:?}/$name"
  mkdir -p "$BUILD/$name"
  tar -xf "$SRC/$archive" -C "$BUILD/$name" --strip-components=1
  cd "$BUILD/$name"
}

# unpack_into DIR ARCHIVE : unpack ARCHIVE into DIR (used for gmp/mpfr/mpc inside gcc).
unpack_into() {
  local dir=$1 archive=$2
  mkdir -p "$dir"
  tar -xf "$SRC/$archive" -C "$dir" --strip-components=1
}

# run_stage NAME FUNCTION : run once; resumable through marker files.
run_stage() {
  local name=$1 fn=$2
  if [ -e "$MARK/done/$name" ]; then
    echo "== [skip] $name (already done)"
    return 0
  fi
  echo "== [start] $name $(date -u +%H:%M:%S)"
  CURRENT_STAGE=$name
  local t0=$SECONDS
  ( "$fn" )
  rm -rf "${BUILD:?}/${name:?}"
  touch "$MARK/done/$name"
  echo "== [done] $name in $((SECONDS - t0))s"
}
