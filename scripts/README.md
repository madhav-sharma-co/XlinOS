<!-- SPDX-FileCopyrightText: 2026 Axion Co. -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->

# Build scripts

Build and image scripts will live here. Scripts must fail clearly on missing prerequisites, avoid modifying the host, use pinned and verified inputs, keep generated files under ignored output directories, return non-zero on failure and support clean rebuilds.

The source-built base (Stage 5) has its own scripts in [`../base/`](../base/README.md).
