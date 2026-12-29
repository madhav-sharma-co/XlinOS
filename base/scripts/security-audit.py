#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
"""Lists what gives a program or account extra rights in the base tree ROOT (run as root).

Fails when something has extra rights that is not on the list below, or anything is not owned by root."""
import os
import stat
import sys

# set-user-ID root programs the base is meant to have (all from shadow and Linux-PAM)
EXPECTED = {"usr/bin/" + n for n in ("chage", "chfn", "chsh", "gpasswd", "newgidmap", "newgrp", "newuidmap",
                                     "passwd", "su")} | {"usr/sbin/unix_chkpwd"}
root = os.path.abspath(sys.argv[1])
skip = {os.path.join(root, d) for d in ("sources", "build", "xlinos-base", "proc", "sys", "dev", "run")}
setid, capable, owned, group_writable, unexpected = [], [], [], [], []
for base, dirs, files in os.walk(root):
    dirs[:] = [d for d in dirs if os.path.join(base, d) not in skip]
    for name in dirs + files:
        path = os.path.join(base, name)
        info = os.lstat(path)
        if stat.S_ISLNK(info.st_mode):
            continue
        shown = "%04o %d:%d /%s" % (stat.S_IMODE(info.st_mode), info.st_uid, info.st_gid, os.path.relpath(path, root))
        if stat.S_ISREG(info.st_mode) and info.st_mode & (stat.S_ISUID | stat.S_ISGID):
            setid.append(shown)
            if os.path.relpath(path, root) not in EXPECTED:
                unexpected.append(shown)
        if stat.S_ISREG(info.st_mode) and "security.capability" in os.listxattr(path, follow_symlinks=False):
            capable.append(shown)
        if info.st_uid != 0:
            owned.append(shown)
        if info.st_mode & stat.S_IWGRP and info.st_gid != 0:
            group_writable.append(shown)
for title, found in (("set-user-ID or set-group-ID programs", setid), ("programs with file capabilities", capable),
                     ("not owned by root", owned), ("writable by a group other than root", group_writable)):
    print("XLINOS-AUDIT: %s: %d" % (title, len(found)))
    for line in sorted(found)[:80]:
        print("XLINOS-AUDIT:   " + line)
for path in ("etc/login.defs", "etc/shells", "etc/pam.d/su", "etc/pam.d/login", "etc/pam.d/system-auth"):
    print("XLINOS-AUDIT: /%s:" % path)
    if not os.path.exists(os.path.join(root, path)):
        unexpected.append("missing /" + path)
        continue
    with open(os.path.join(root, path)) as f:
        for line in f:
            if line.strip() and not line.startswith("#"):
                print("XLINOS-AUDIT:   " + line.rstrip())
wants = os.path.join(root, "etc/systemd/system")
for d in sorted(os.listdir(wants)):
    if d.endswith(".wants"):
        print("XLINOS-AUDIT: enabled for %s: %s" % (d[:-6], " ".join(sorted(os.listdir(os.path.join(wants, d))))))
problems = unexpected + capable + owned + group_writable
for line in problems:
    print("XLINOS-AUDIT: not expected: " + line)
sys.exit(1 if problems else 0)
