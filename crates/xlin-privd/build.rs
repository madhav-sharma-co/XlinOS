// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

// Link the PAM runtime library by its file name, so no development package (libpam.so) is needed to build.
fn main() {
    println!("cargo:rustc-link-lib=dylib:+verbatim=libpam.so.0");
}
