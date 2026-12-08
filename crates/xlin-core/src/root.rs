// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

use crate::error::{Error, Result};
use crate::json::Json;
use std::fs;
use std::path::{Path, PathBuf};

/// Where system files are read from. [`Root::host`] is the running system (`/`); any other
/// directory is a tree laid out like one (a test fixture, or a mounted system seen from a rescue shell).
#[derive(Debug, Clone)]
pub struct Root {
    base: PathBuf,
}

/// A value that could not be read, and why.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Unavailable {
    pub field: String,
    pub reason: String,
}

impl Root {
    pub fn host() -> Root {
        Root {
            base: PathBuf::from("/"),
        }
    }

    pub fn new(base: impl Into<PathBuf>) -> Root {
        Root { base: base.into() }
    }

    /// True when this is the running system, so live queries (systemd, `df`) are meaningful.
    pub fn is_host(&self) -> bool {
        self.base == Path::new("/")
    }

    pub fn path(&self, rel: &str) -> PathBuf {
        self.base.join(rel.trim_start_matches('/'))
    }

    pub fn exists(&self, rel: &str) -> bool {
        self.path(rel).exists()
    }

    /// Reads a file. Bytes that are not valid UTF-8 are replaced, never rejected.
    pub fn read(&self, rel: &str) -> Result<String> {
        match fs::read(self.path(rel)) {
            Ok(bytes) => Ok(String::from_utf8_lossy(&bytes).into_owned()),
            Err(e) => Err(Error::from_io(rel, e)),
        }
    }

    /// Reads a file for an optional field; on failure records why in `notes` and returns `None`.
    pub fn read_note(
        &self,
        rel: &str,
        field: &str,
        notes: &mut Vec<Unavailable>,
    ) -> Option<String> {
        match self.read(rel) {
            Ok(text) => Some(text),
            Err(e) => {
                notes.push(Unavailable {
                    field: field.to_string(),
                    reason: e.to_string(),
                });
                None
            }
        }
    }

    /// Names in a directory, sorted.
    pub fn list_dir(&self, rel: &str) -> Result<Vec<String>> {
        let entries = fs::read_dir(self.path(rel)).map_err(|e| Error::from_io(rel, e))?;
        let mut names: Vec<String> = entries
            .filter_map(|entry| entry.ok())
            .map(|entry| entry.file_name().to_string_lossy().into_owned())
            .collect();
        names.sort();
        Ok(names)
    }
}

/// The `"unavailable"` object of a JSON report: field name to reason. Always present, possibly empty.
pub fn unavailable_json(notes: &[Unavailable]) -> Json {
    Json::Obj(
        notes
            .iter()
            .map(|n| (n.field.clone(), Json::Str(n.reason.clone())))
            .collect(),
    )
}
