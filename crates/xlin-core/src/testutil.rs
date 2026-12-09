// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Test helpers: a temporary directory tree built from (path, contents) pairs, and the shared fixture.

use crate::Root;
use std::fs;
use std::path::PathBuf;
use std::sync::atomic::{AtomicU64, Ordering};

static COUNTER: AtomicU64 = AtomicU64::new(0);

pub struct TempTree {
    dir: PathBuf,
}

impl TempTree {
    pub fn new(files: &[(&str, &str)]) -> TempTree {
        let id = COUNTER.fetch_add(1, Ordering::SeqCst);
        let dir = std::env::temp_dir().join(format!("xlin-core-test-{}-{id}", std::process::id()));
        for (rel, contents) in files {
            let path = dir.join(rel.trim_start_matches('/'));
            fs::create_dir_all(path.parent().unwrap()).unwrap();
            fs::write(path, contents).unwrap();
        }
        fs::create_dir_all(&dir).unwrap();
        TempTree { dir }
    }

    pub fn root(&self) -> Root {
        Root::new(&self.dir)
    }
}

impl Drop for TempTree {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.dir);
    }
}

/// The checked-in tree that looks like the XlinOS live image.
pub fn fixture() -> Root {
    Root::new(concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/tests/fixtures/xlinos-live"
    ))
}
