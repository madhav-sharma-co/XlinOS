#!/bin/bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# X4a inside the chroot: Linux-PAM 1.7.4, shadow 4.20.2 rebuilt with PAM (BLFS procedure), the PAM
# configuration for login/passwd/su and friends. No package test suites are run.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=chroot-common.sh
. "$here/chroot-common.sh"
# shellcheck source=stages-x4a.sh
. "$here/stages-x4a.sh"
trap 'echo "X4A FAILED in stage: ${CURRENT_STAGE:-unknown}" >&2' ERR

[ -e "$MARK/done/cleanup" ] || { echo "X3b-2 result not found (stage cleanup not done)" >&2; exit 1; }

run_stage linux-pam    stage_linux_pam
run_stage shadow-pam   stage_shadow_pam
run_stage pam-config   stage_pam_config

{
  echo "x4a=complete"
  echo "x4a_built_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
} >> "$MARK/BUILD-INFO"
echo "X4A COMPLETE"
