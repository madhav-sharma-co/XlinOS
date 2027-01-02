#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# The graphics steps take long to build, so their files are kept as layers that are unpacked onto the base.
#   x7-layer.sh files STAMP              list what was added to $LFS after the file STAMP was made
#   x7-layer.sh pack LIST OUT.tar.zst    pack the listed files
#   x7-layer.sh runtime X7A.tar.zst      list the files of the X7a layer that the installed system needs
set -euo pipefail
: "${LFS:?LFS must be set}"
case ${1:?} in
  files)
    sudo find "$LFS" -xdev -mindepth 1 \( -path "$LFS/build" -o -path "$LFS/sources" -o -path "$LFS/xlinos-base" \
        -o -path "$LFS/.xlinos-x3b" -o -path "$LFS/dev" -o -path "$LFS/proc" -o -path "$LFS/sys" -o -path "$LFS/run" \
        -o -path "$LFS/tmp" -o -path "$LFS/var/tmp" -o -path "$LFS/var/cache" -o -path "$LFS/root" \
        -o -path "$LFS/etc/ld.so.cache" -o -path "$LFS/usr/share/info/dir" \) -prune -o -cnewer "${2:?}" -printf './%P\n'
    ;;
  pack)
    sudo tar -C "$LFS" --numeric-owner --no-recursion -T "${2:?}" -cf - | zstd -T0 -10 -q -f -o "${3:?}"
    ls -l "$3"
    ;;
  runtime)
    # not needed to run: CMake, Clang, LLVM's tools, headers and static libraries, the SPIR-V programs and the Python
    # modules that only the build uses
    zstd -dc "${2:?}" | tar -t | sed 's|/$||' | grep -vE \
      -e '^\./usr/(bin|libexec)(/|$)' \
      -e '^\./usr/include/(llvm|llvm-c|clang|clang-c|spirv|spirv-tools|LLVMSPIRVLib)(/|$)' \
      -e '^\./usr/lib/(clang|cmake/llvm|cmake/clang|python3[^/]*)(/|$)' \
      -e '^\./usr/lib/[^/]*\.a$' \
      -e '^\./usr/lib/lib(clang|LTO|Remarks)[^/]*$' \
      -e '^\./usr/share/(cmake[^/]*|clang|opt-viewer|scan-build|scan-view|doc/cmake)(/|$)'
    ;;
  *) echo "usage: x7-layer.sh files|pack|runtime ..." >&2; exit 2 ;;
esac
