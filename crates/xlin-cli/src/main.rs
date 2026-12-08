// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

#![forbid(unsafe_code)]

fn main() {
    std::process::exit(xlin_cli::run(std::env::args().skip(1).collect()));
}
