<!-- SPDX-FileCopyrightText: 2026 Axion Co. -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->

# Licensing and notices

XlinOS will integrate components with different copyright holders and licences. The repository's own licence does not replace component licences.

## Before distributing an image

- Preserve the Xlin kernel's Linux licensing terms and notices.
- Inventory userspace packages, bootloader components, firmware blobs and tools.
- Record package name, version, source, licence expression and required notices/source offer.
- Include applicable licence texts and attribution notices in distribution materials.
- Review firmware and trademark restrictions separately.
- Generate and retain an SBOM for every release candidate.
- Review the distribution model before public binary redistribution.

New documentation should include SPDX headers. New scripts and source files must select an appropriate licence and include the corresponding identifier. Do not add a blanket licence until the project owner selects one for the repository and its file classes.

**Original Rust components: `MIT OR Apache-2.0` (approved by the maintainer; applied in the Stage 1 pull request).** It covers the original Rust code of the Xlin CLI and `xlin-core`: each Rust source file and `Cargo.toml` carries an SPDX header, and the licence texts are `crates/LICENSE-MIT` and `crates/LICENSE-APACHE`. `CC-BY-4.0` is kept for documentation and the existing `GPL-3.0-or-later` tags are kept on the existing scripts. It applies only to code Axion Co. owns and does not add a project-wide licence or a root `LICENSE` file. Upstream components keep their own licences and notices, and XPM, if derived from pacman, stays `GPL-2.0-or-later` as a separate program. Rationale and rules: [DEVELOPMENT.md](DEVELOPMENT.md) section 5.

No XlinOS image is currently distributed. The userspace, bootloader and package set are not selected, so a complete image-level licence inventory is not yet possible.
