<!--
SPDX-FileCopyrightText: 2026 Axion Co.
SPDX-License-Identifier: CC-BY-4.0
-->

# xpm

XPM is planned as a renamed derivative of pacman ([../docs/XPM-DESIGN.md](../docs/XPM-DESIGN.md)). **Status: milestones X0 and X1 only.** The pinned upstream source is stored here unmodified and built unmodified in CI; nothing has been renamed and no `xpm` program exists yet.

- `upstream.env`: the pin (version, commit, SHA-256 of the tar).
- `upstream/pacman-v7.1.0.tar.xz`: the pacman 7.1.0 tag archive, compressed with xz. It is **third-party code under GPL-2.0-or-later** (see `COPYING` inside the archive; authorship is in its `AUTHORS`). It is not covered by the MIT OR Apache-2.0 licence of the Rust crates and stays a separate program.
- `../scripts/verify-xpm-source.sh`: verifies the pin and unpacks the source.
- `../.github/workflows/xpm.yml`: the CI job.

The copy was attached by the maintainer on 2026-12-12; no upstream signature was verified, because a GitLab tag archive carries none.
