#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# XlinOS base, step X3a: LFS 13.1 (systemd) cross toolchain + temporary tools.
#   LFS=/some/empty/dir base/build-x3a.sh        (not as root)
# Sources must already be in $LFS/sources (base/scripts/fetch-sources.sh).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=scripts/common.sh
. "$here/scripts/common.sh"
# shellcheck source=scripts/stages-ch5.sh
. "$here/scripts/stages-ch5.sh"
# shellcheck source=scripts/stages-ch6.sh
. "$here/scripts/stages-ch6.sh"
trap 'echo "X3A FAILED in stage: ${CURRENT_STAGE:-unknown}" >&2' ERR

run_stage layout          stage_layout
run_stage binutils-pass1  stage_binutils_pass1
run_stage gcc-pass1       stage_gcc_pass1
run_stage linux-headers   stage_linux_headers
run_stage glibc           stage_glibc
run_stage libstdcxx       stage_libstdcxx
run_stage m4              stage_m4
run_stage ncurses         stage_ncurses
run_stage bash            stage_bash
run_stage coreutils       stage_coreutils
run_stage diffutils       stage_diffutils
run_stage file            stage_file
run_stage findutils       stage_findutils
run_stage gawk            stage_gawk
run_stage grep            stage_grep
run_stage gzip            stage_gzip
run_stage make            stage_make
run_stage patch           stage_patch
run_stage sed             stage_sed
run_stage tar             stage_tar
run_stage xz              stage_xz
run_stage binutils-pass2  stage_binutils_pass2
run_stage gcc-pass2       stage_gcc_pass2

{
  echo "x3a=complete"
  echo "lfs_book=13.1-systemd"
  echo "lfs_tgt=$LFS_TGT"
  echo "built_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "xlinos_commit=${GITHUB_SHA:-local}"
} > "$MARK/BUILD-INFO"
echo "X3A COMPLETE"
