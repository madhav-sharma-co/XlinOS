#!/bin/bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# X3b-1 inside the chroot: LFS 13.1 (systemd) chapter 7 steps and chapter 8 up to the final GCC.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=chroot-common.sh
. "$here/chroot-common.sh"
# shellcheck source=stages-ch7.sh
. "$here/stages-ch7.sh"
# shellcheck source=stages-ch8a.sh
. "$here/stages-ch8a.sh"
# shellcheck source=stages-ch8b.sh
. "$here/stages-ch8b.sh"
trap 'echo "X3B1 FAILED in stage: ${CURRENT_STAGE:-unknown}" >&2' ERR

run_stage ch7-dirs-files   stage_ch7_dirs_files
run_stage ch7-gettext      stage_ch7_gettext
run_stage ch7-bison        stage_ch7_bison
run_stage ch7-perl         stage_ch7_perl
run_stage ch7-zlib         stage_ch7_zlib
run_stage ch7-mpdecimal    stage_ch7_mpdecimal
run_stage ch7-python       stage_ch7_python
run_stage ch7-texinfo      stage_ch7_texinfo
run_stage ch7-util-linux   stage_ch7_util_linux
run_stage ch7-cleanup      stage_ch7_cleanup

run_stage man-pages        stage_man_pages
run_stage iana-etc         stage_iana_etc
run_stage glibc-final      stage_glibc_final
run_stage zlib-final       stage_zlib_final
run_stage bzip2            stage_bzip2
run_stage xz-final         stage_xz_final
run_stage lz4              stage_lz4
run_stage zstd             stage_zstd
run_stage file-final       stage_file_final
run_stage readline         stage_readline
run_stage pcre2            stage_pcre2
run_stage m4-final         stage_m4_final
run_stage bc               stage_bc
run_stage flex             stage_flex
run_stage ninja            stage_ninja
run_stage pkgconf          stage_pkgconf
run_stage binutils-final   stage_binutils_final
run_stage gmp              stage_gmp
run_stage mpfr             stage_mpfr
run_stage mpc              stage_mpc
run_stage attr             stage_attr
run_stage acl              stage_acl
run_stage libcap           stage_libcap
run_stage libxcrypt        stage_libxcrypt
run_stage shadow           stage_shadow
run_stage gawk-final       stage_gawk_final
run_stage gcc-final        stage_gcc_final

{
  echo "x3b1=complete"
  echo "lfs_book=13.1-systemd"
  echo "built_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
} > "$MARK/BUILD-INFO"
echo "X3B1 COMPLETE"
