<!-- SPDX-FileCopyrightText: 2026 Axion Co. -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->

# Test fixtures

`xlinos-live/` is a small tree laid out like a running XlinOS live image (`/proc`, `/sys`, `/etc`, `/usr/lib`).
The values are modelled on the live test image and the Dell Latitude 7390, but they are **test data written by
hand, not a capture from a machine**. `xlin --root DIR` and the `xlin-core` tests read it instead of the real
system. It contains a process with a space and parentheses in its name (pid 700) and a kernel thread (pid 2) to
exercise the parsers.
