# shellcheck shell=bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Helpers for the build steps that run INSIDE the chroot (LFS chapters 7 and 8).
# Source this file from a script that runs under "chroot $LFS ... /bin/bash".

[ "$(id -u)" = 0 ] || { echo "chroot steps must run as root inside the chroot" >&2; return 1 2>/dev/null || exit 1; }
[ -e /xlinos-base/.in-chroot ] || { echo "not inside the XlinOS build chroot; refusing to run on the host" >&2; return 1 2>/dev/null || exit 1; }

set +h
umask 022
export LC_ALL=POSIX
export PATH=/usr/bin:/usr/sbin
MAKEFLAGS=-j$(nproc)
export MAKEFLAGS
TESTSUITEFLAGS=-j$(nproc)
export TESTSUITEFLAGS

SRC=/sources
BUILD=/build
MARK=/.xlinos-x3b
mkdir -p "$BUILD" "$MARK/done"

unpack() {                      # unpack NAME ARCHIVE
  local name=$1 archive=$2
  rm -rf "${BUILD:?}/$name"
  mkdir -p "$BUILD/$name"
  tar -xf "$SRC/$archive" -C "$BUILD/$name" --strip-components=1
  cd "$BUILD/$name"
}

unpack_into() {                 # unpack_into DIR ARCHIVE
  mkdir -p "$1"
  tar -xf "$SRC/$2" -C "$1" --strip-components=1
}

run_stage() {                   # run_stage NAME FUNCTION : once; resumable by marker file
  local name=$1 fn=$2
  if [ -e "$MARK/done/$name" ]; then echo "== [skip] $name (already done)"; return 0; fi
  echo "== [start] $name $(date -u +%H:%M:%S)"
  CURRENT_STAGE=$name
  local t0=$SECONDS
  ( "$fn" )
  rm -rf "${BUILD:?}"/*
  touch "$MARK/done/$name"
  echo "== [done] $name in $((SECONDS - t0))s"
}
