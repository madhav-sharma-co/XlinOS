#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
"""Temporary diagnostic: which paths under ROOT are writable by everyone, and which build stage made them."""
import collections
import os
import stat
import sys

root = sys.argv[1].rstrip("/")
marks = []
for d in (".xlinos-x3a/done", ".xlinos-x3b/done", ".xlinos-x4a/done"):
    p = os.path.join(root, d)
    if os.path.isdir(p):
        marks += [(os.stat(os.path.join(p, n)).st_mtime, d.split("/")[0][-3:] + ":" + n) for n in os.listdir(p)]
marks.sort()


def stage(t):
    return next((n for m, n in marks if t <= m + 1), "later")


bad, good = [], collections.Counter()
for base, dirs, files in os.walk(root):
    for n in dirs + files:
        p = os.path.join(base, n)
        s = os.lstat(p)
        if stat.S_ISLNK(s.st_mode):
            continue
        if s.st_mode & 0o002 and not s.st_mode & stat.S_ISVTX:
            bad.append((s.st_mode, s.st_mtime, p[len(root):]))
        elif stat.S_ISREG(s.st_mode):
            good[stage(s.st_mtime)] += 1
print("modes of world-writable paths:", collections.Counter(oct(stat.S_IMODE(m)) for m, _, _ in bad).most_common())
files = [b for b in bad if stat.S_ISREG(b[0])]
by = collections.Counter(stage(t) for _, t, _ in files)
print("world-writable files by stage (bad/good):", [(k, v, good[k]) for k, v in sorted(by.items(), key=lambda x: -x[1])][:40])
print("stages in order:", [n for _, n in marks])
for p in ("", "/etc", "/etc/passwd", "/etc/shadow", "/etc/group", "/etc/profile", "/etc/pam.d/other", "/etc/pam.d/xlin-sur",
          "/usr/bin", "/usr/bin/bash", "/usr/bin/su", "/usr/bin/passwd", "/usr/lib", "/usr/lib/systemd/systemd",
          "/usr/lib/libc.so.6", "/usr/lib/security/pam_unix.so"):
    try:
        s = os.stat(root + p)
        print("  %04o %d:%d %s" % (stat.S_IMODE(s.st_mode), s.st_uid, s.st_gid, p or "/"), "stage", stage(s.st_mtime))
    except OSError:
        print("  missing", p)
print("sample:", [(oct(stat.S_IMODE(m)), p) for m, _, p in files[::max(1, len(files) // 60)]])
