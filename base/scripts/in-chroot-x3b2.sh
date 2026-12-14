#!/bin/bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# X3b-2 inside the chroot: the rest of LFS 13.1 (systemd) chapter 8 (8.33 Ncurses ... 8.85 Cleaning Up).
# Needs the X3b-1 result. No package test suites are run.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=chroot-common.sh
. "$here/chroot-common.sh"
# shellcheck source=stages-ch8c.sh
. "$here/stages-ch8c.sh"
# shellcheck source=stages-ch8d.sh
. "$here/stages-ch8d.sh"
trap 'echo "X3B2 FAILED in stage: ${CURRENT_STAGE:-unknown}" >&2' ERR

[ -e "$MARK/done/gcc-final" ] || { echo "X3b-1 result not found (stage gcc-final not done)" >&2; exit 1; }

run_stage ncurses-final     stage_ncurses_final
run_stage sed-final         stage_sed_final
run_stage psmisc            stage_psmisc
run_stage gettext-final     stage_gettext_final
run_stage bison-final       stage_bison_final
run_stage grep-final        stage_grep_final
run_stage bash-final        stage_bash_final
run_stage libtool           stage_libtool
run_stage gdbm              stage_gdbm
run_stage gperf             stage_gperf
run_stage expat             stage_expat
run_stage inetutils         stage_inetutils
run_stage less              stage_less
run_stage perl-final        stage_perl_final
run_stage autoconf          stage_autoconf
run_stage automake          stage_automake
run_stage openssl           stage_openssl
run_stage libelf            stage_libelf
run_stage libffi            stage_libffi
run_stage sqlite            stage_sqlite
run_stage mpdecimal-final   stage_mpdecimal
run_stage python-final      stage_python_final
run_stage flit-core         stage_flit_core
run_stage packaging         stage_packaging
run_stage wheel             stage_wheel
run_stage setuptools        stage_setuptools
run_stage meson             stage_meson
run_stage kmod              stage_kmod
run_stage coreutils-final   stage_coreutils_final
run_stage diffutils-final   stage_diffutils_final
run_stage findutils-final   stage_findutils_final
run_stage groff             stage_groff
run_stage grub              stage_grub
run_stage gzip-final        stage_gzip
run_stage iproute2          stage_iproute2
run_stage kbd               stage_kbd
run_stage libpipeline       stage_libpipeline
run_stage make-final        stage_make_final
run_stage patch-final       stage_patch_final
run_stage tar-final         stage_tar_final
run_stage texinfo-final     stage_texinfo_final
run_stage vim               stage_vim
run_stage markupsafe        stage_markupsafe
run_stage jinja2            stage_jinja2
run_stage systemd           stage_systemd
run_stage dbus              stage_dbus
run_stage man-db            stage_man_db
run_stage procps-ng         stage_procps_ng
run_stage util-linux-final  stage_util_linux_final
run_stage e2fsprogs         stage_e2fsprogs
run_stage stripping         stage_stripping
run_stage cleanup           stage_cleanup

{
  echo "x3b2=complete"
  echo "built_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
} >> "$MARK/BUILD-INFO"
echo "X3B2 COMPLETE"
