// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

use std::fmt;
use std::io;

pub type Result<T> = std::result::Result<T, Error>;

/// Why a command could not produce its result.
#[derive(Debug)]
pub enum Error {
    /// A required source could not be read.
    Io { path: String, source: io::Error },
    /// A required source exists but the current user may not read it.
    PermissionDenied { path: String },
    /// A named thing (for example a user account) does not exist.
    NotFound { what: String },
    /// This system cannot provide the information (for example systemd is not running).
    Unsupported(String),
    /// Something else went wrong (for example a helper program failed).
    Failed(String),
}

impl Error {
    pub fn from_io(path: &str, source: io::Error) -> Error {
        if source.kind() == io::ErrorKind::PermissionDenied {
            Error::PermissionDenied {
                path: path.to_string(),
            }
        } else {
            Error::Io {
                path: path.to_string(),
                source,
            }
        }
    }

    /// The process exit code documented in `docs/CLI-SPECIFICATION.md`.
    pub fn exit_code(&self) -> i32 {
        match self {
            Error::PermissionDenied { .. } => 3,
            Error::Unsupported(_) => 4,
            _ => 1,
        }
    }
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Error::Io { path, source } => {
                let text = source.to_string();
                let text = text
                    .split(" (os error")
                    .next()
                    .unwrap_or(&text)
                    .to_lowercase();
                write!(f, "cannot read {path}: {text}")
            }
            Error::PermissionDenied { path } => write!(f, "permission denied reading {path}"),
            Error::NotFound { what } => write!(f, "{what} not found"),
            Error::Unsupported(msg) | Error::Failed(msg) => f.write_str(msg),
        }
    }
}

impl std::error::Error for Error {}
