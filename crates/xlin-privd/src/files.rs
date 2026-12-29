// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Reading and replacing one system file for SUR (`file-read`, `file-write`).
//!
//! Which names are allowed is decided by `xlin_core::privilege::check_system_path`. This module makes sure the
//! name leads where it says: no part of it may be a link, and every directory on the way must belong to root and
//! not be writable by others, so no one with less rights can redirect a SUR write. A file is replaced in one step
//! (write a new file, rename it over the old one), keeps its owner and permissions, and the old content is kept
//! in a directory only root can read.

use std::fs;
use std::io::Write;
use std::os::unix::fs::{fchown, DirBuilderExt, MetadataExt, OpenOptionsExt, PermissionsExt};
use std::path::{Path, PathBuf};
use xlin_core::privilege::{content_tag, MAX_FILE_BYTES, NEW_FILE_TAG};

/// The directories and the owner the checks use. Tests use a temporary directory instead of `/`.
pub struct Places {
    /// Directories are checked from the file up to and including this one.
    top: PathBuf,
    backups: PathBuf,
    /// Who must own the directories, and who owns a new file.
    owner: u32,
    group: u32,
}

impl Places {
    pub fn host() -> Places {
        Places {
            top: PathBuf::from("/"),
            backups: PathBuf::from("/var/lib/xlin/backups"),
            owner: 0,
            group: 0,
        }
    }
}

fn failed(what: &str, path: &Path, e: &std::io::Error) -> String {
    format!("cannot {what} {}: {e}", path.display())
}

/// Checks the way to `path`. `Ok(None)` means the file does not exist yet (its directory does).
fn check_place(path: &Path, places: &Places) -> Result<Option<fs::Metadata>, String> {
    for dir in path.ancestors().skip(1) {
        let meta = fs::symlink_metadata(dir).map_err(|e| failed("look at", dir, &e))?;
        if !meta.is_dir() {
            return Err(format!(
                "{} is a link or not a directory; use the real location of the file",
                dir.display()
            ));
        }
        if meta.uid() != places.owner || meta.mode() & 0o022 != 0 {
            return Err(format!(
                "{} can be changed by others than root, so files in it are not edited this way",
                dir.display()
            ));
        }
        if dir == places.top {
            break;
        }
    }
    match fs::symlink_metadata(path) {
        Ok(meta) if meta.is_file() => Ok(Some(meta)),
        Ok(meta) if meta.file_type().is_symlink() => {
            let target = fs::read_link(path).map_err(|e| failed("read", path, &e))?;
            Err(format!(
                "{} is a link to {}; edit that file instead",
                path.display(),
                target.display()
            ))
        }
        Ok(_) => Err(format!("{} is not a file", path.display())),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(None),
        Err(e) => Err(failed("look at", path, &e)),
    }
}

fn check_content(content: &[u8]) -> Result<(), String> {
    if content.len() > MAX_FILE_BYTES {
        return Err(format!(
            "the file is larger than {} KiB",
            MAX_FILE_BYTES / 1024
        ));
    }
    if content.contains(&0) || std::str::from_utf8(content).is_err() {
        return Err("this is not a text file".to_string());
    }
    Ok(())
}

fn load(path: &Path, meta: &fs::Metadata) -> Result<Vec<u8>, String> {
    if meta.len() > MAX_FILE_BYTES as u64 {
        return Err(format!(
            "the file is larger than {} KiB",
            MAX_FILE_BYTES / 1024
        ));
    }
    let content = fs::read(path).map_err(|e| failed("read", path, &e))?;
    check_content(&content)?;
    Ok(content)
}

/// The answer to `file-read`: `present` and the content on the following lines, or `absent`.
pub fn read(path: &Path, places: &Places) -> Result<String, String> {
    match check_place(path, places)? {
        None => Ok("absent\n".to_string()),
        Some(meta) => {
            let content = load(path, &meta)?;
            Ok(format!("present\n{}", String::from_utf8_lossy(&content)))
        }
    }
}

/// Writes `content` to a new file with these permissions and owner. The file must not exist.
fn create(path: &Path, content: &[u8], mode: u32, uid: u32, gid: u32) -> Result<(), String> {
    let mut file = fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(path)
        .map_err(|e| failed("create", path, &e))?;
    file.write_all(content)
        .and_then(|()| fchown(&file, Some(uid), Some(gid)))
        // after the owner: changing the owner clears some permission bits
        .and_then(|()| file.set_permissions(fs::Permissions::from_mode(mode)))
        .and_then(|()| file.sync_all())
        .map_err(|e| failed("write", path, &e))
}

/// Keeps the content that is about to be replaced. Returns where.
fn back_up(path: &Path, content: &[u8], places: &Places) -> Result<PathBuf, String> {
    let copy = places.backups.join(path.strip_prefix("/").unwrap_or(path));
    if let Some(dir) = copy.parent() {
        fs::DirBuilder::new()
            .recursive(true)
            .mode(0o700)
            .create(dir)
            .map_err(|e| failed("create", dir, &e))?;
    }
    let _ = fs::remove_file(&copy);
    create(&copy, content, 0o600, places.owner, places.group)?;
    Ok(copy)
}

/// Replaces `path` with `content`, if its content still has the tag `base` (`new`: it did not exist).
pub fn write(path: &Path, base: &str, content: &[u8], places: &Places) -> Result<String, String> {
    check_content(content)?;
    let meta = check_place(path, places)?;
    let old = meta.as_ref().map(|m| load(path, m)).transpose()?;
    let current = old.as_deref().map_or(NEW_FILE_TAG.to_string(), content_tag);
    if current != base {
        return Err(format!(
            "{} changed after it was opened, so nothing was written",
            path.display()
        ));
    }
    if old.as_deref() == Some(content) {
        return Ok("Nothing to change.\n".to_string());
    }
    let kept = old
        .as_deref()
        .map(|old| back_up(path, old, places))
        .transpose()?;
    let (mode, uid, gid) = meta.map_or((0o644, places.owner, places.group), |m| {
        (m.mode() & 0o7777, m.uid(), m.gid())
    });
    let (Some(dir), Some(name)) = (path.parent(), path.file_name()) else {
        return Err("not a file name".to_string());
    };
    let temporary = dir.join(format!(".{}.xlin-new", name.to_string_lossy()));
    let _ = fs::remove_file(&temporary);
    let replaced = create(&temporary, content, mode, uid, gid)
        .and_then(|()| fs::rename(&temporary, path).map_err(|e| failed("replace", path, &e)));
    if let Err(why) = replaced {
        let _ = fs::remove_file(&temporary);
        return Err(why);
    }
    // make the rename itself durable
    if let Ok(dir) = fs::File::open(dir) {
        let _ = dir.sync_all();
    }
    Ok(match kept {
        Some(copy) => format!(
            "Saved {}. The previous version is in {}.\n",
            path.display(),
            copy.display()
        ),
        None => format!("Created {}.\n", path.display()),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::symlink;
    use std::sync::atomic::{AtomicU32, Ordering};

    struct Tree(PathBuf, Places);

    impl Tree {
        fn new() -> Tree {
            static N: AtomicU32 = AtomicU32::new(0);
            let dir = std::env::temp_dir().join(format!(
                "xlin-files-test-{}-{}",
                std::process::id(),
                N.fetch_add(1, Ordering::SeqCst)
            ));
            fs::create_dir_all(dir.join("etc")).unwrap();
            for d in [dir.clone(), dir.join("etc")] {
                fs::set_permissions(d, fs::Permissions::from_mode(0o755)).unwrap();
            }
            let me = fs::metadata(&dir).unwrap();
            let places = Places {
                top: dir.clone(),
                backups: dir.join("backups"),
                owner: me.uid(),
                group: me.gid(),
            };
            Tree(dir, places)
        }
    }

    impl Drop for Tree {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    #[test]
    fn a_new_file_is_created_and_then_replaced_keeping_its_permissions() {
        let t = Tree::new();
        let file = t.0.join("etc/a.conf");
        assert_eq!(read(&file, &t.1).unwrap(), "absent\n");
        assert!(write(&file, NEW_FILE_TAG, b"one\n", &t.1)
            .unwrap()
            .starts_with("Created"));
        assert_eq!(read(&file, &t.1).unwrap(), "present\none\n");
        assert_eq!(fs::metadata(&file).unwrap().mode() & 0o7777, 0o644);
        fs::set_permissions(&file, fs::Permissions::from_mode(0o640)).unwrap();
        let said = write(&file, &content_tag(b"one\n"), b"two\n", &t.1).unwrap();
        assert!(said.contains("previous version"), "{said}");
        assert_eq!(fs::read(&file).unwrap(), b"two\n");
        assert_eq!(fs::metadata(&file).unwrap().mode() & 0o7777, 0o640);
        let copy = t.1.backups.join(file.strip_prefix("/").unwrap());
        assert_eq!(fs::read(&copy).unwrap(), b"one\n");
        assert_eq!(fs::metadata(&copy).unwrap().mode() & 0o7777, 0o600);
        assert_eq!(fs::read_dir(t.0.join("etc")).unwrap().count(), 1);
    }

    #[test]
    fn a_file_that_changed_meanwhile_is_left_alone() {
        let t = Tree::new();
        let file = t.0.join("etc/a");
        fs::write(&file, "theirs\n").unwrap();
        for base in [NEW_FILE_TAG.to_string(), content_tag(b"mine\n")] {
            assert!(write(&file, &base, b"x", &t.1)
                .unwrap_err()
                .contains("changed"));
        }
        assert_eq!(fs::read(&file).unwrap(), b"theirs\n");
    }

    #[test]
    fn links_and_open_directories_are_refused() {
        let t = Tree::new();
        let real = t.0.join("etc/real");
        fs::write(&real, "keep\n").unwrap();
        let link = t.0.join("etc/link");
        symlink(&real, &link).unwrap();
        assert!(read(&link, &t.1).unwrap_err().contains("is a link to"));
        assert!(write(&link, NEW_FILE_TAG, b"x", &t.1).is_err());

        symlink(t.0.join("etc"), t.0.join("alias")).unwrap();
        assert!(read(&t.0.join("alias/real"), &t.1).is_err());

        let open = t.0.join("open");
        fs::create_dir(&open).unwrap();
        fs::set_permissions(&open, fs::Permissions::from_mode(0o777)).unwrap();
        assert!(write(&open.join("a"), NEW_FILE_TAG, b"x", &t.1)
            .unwrap_err()
            .contains("others than root"));
        assert_eq!(fs::read(&real).unwrap(), b"keep\n");
    }

    #[test]
    fn only_text_of_a_sensible_size_is_handled() {
        let t = Tree::new();
        let file = t.0.join("etc/bin");
        fs::write(&file, [0u8, 1, 2]).unwrap();
        assert!(read(&file, &t.1).unwrap_err().contains("not a text file"));
        fs::write(&file, vec![b'a'; MAX_FILE_BYTES + 1]).unwrap();
        assert!(read(&file, &t.1).unwrap_err().contains("larger"));
        assert!(write(&t.0.join("etc/new"), NEW_FILE_TAG, &[0xff], &t.1).is_err());
    }
}
