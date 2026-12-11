// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `xlin-core`: read-only system-management logic for XlinOS.
//!
//! Every function reads real operating-system state (`/proc`, `/sys`, `/etc`, systemd) through a
//! [`Root`], so tests can point it at a fixture tree. Results are plain structs that serialise to
//! JSON through [`json::ToJson`]. Nothing here writes to the system.
//!
//! A value that cannot be read is reported as unavailable with the reason; it is never invented.

#![forbid(unsafe_code)]

pub mod doctor;
pub mod error;
pub mod hardware;
pub mod json;
pub mod privilege;
pub mod process;
pub mod root;
pub mod security;
pub mod service;
pub mod system;
pub mod user;

pub use error::{Error, Result};
pub use root::{Root, Unavailable};

/// Version of this library (the same number as the `xlin` executable).
pub const VERSION: &str = env!("CARGO_PKG_VERSION");

/// Version of the JSON output format. Increases only when a field is removed or changes meaning.
pub const JSON_SCHEMA: u64 = 1;

#[cfg(test)]
pub(crate) mod testutil;
