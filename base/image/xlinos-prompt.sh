# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# XlinOS prompt: user@host, directory, then the symbol of the privilege level. `xlin prompt` decides the symbol from
# the process identity and root-owned session files, never from a variable.
if [ -n "${BASH_VERSION-}" ]; then
  case $- in
    *i*) PS1='\u@\h \w $(/usr/bin/xlin prompt 2>/dev/null || printf ">") ' ;;
  esac
fi
