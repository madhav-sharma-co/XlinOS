<!-- SPDX-FileCopyrightText: 2026 Axion Co. -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->

# Contributing to XlinOS

XlinOS is the operating system integration project built around the Xlin kernel.

## Project boundaries

- Kernel source, configuration, patches and kernel build logic belong in [Xlin](https://github.com/madhav-sharma-co/Xlin).
- Root filesystem, userspace, system configuration, image assembly, installer and OS-level tests belong in XlinOS.
- Changes crossing this boundary should update the integration contract in both projects.

## Before implementation

1. Read [the architecture](docs/ARCHITECTURE.md), [roadmap](docs/ROADMAP.md) and [product direction](docs/PRODUCT-DIRECTION.md).
2. Check whether the behavior is already owned by Xlin.
3. For a significant architectural choice, add a decision record under docs/decisions/.
4. Pin external inputs and document how they are verified.
5. For package-management work, read [XPM-PRODUCT-PLAN.md](docs/XPM-PRODUCT-PLAN.md) and inspect the actual XPM source in Axion-Co/XLIN.

## Engineering expectations

- Prefer small, reviewable changes.
- Do not claim a feature works unless it has been tested; include exact commands and environment.
- Keep build outputs, downloaded source trees and credentials out of Git.
- Do not disable signature or checksum verification as a workaround.
- Preserve upstream copyright and licence notices.
- Add tests for build scripts and image integration behavior.
- Keep documentation honest about target hardware and limitations.
- Follow the priority: make a dependable working OS first, then invest in visual polish and future ecosystem features.
- Do not implement future Xlin ID/public-profile features unless the maintainer explicitly reprioritizes them.

## Validation

Run `bash tests/repository-selftest.sh` and `bash tests/docs-check.sh`. More build and boot checks will be added as implementation lands. Workflow, coding standards, licensing, versioning and release rules: [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md); build and test layers: [docs/BUILD-AND-TESTING.md](docs/BUILD-AND-TESTING.md).
