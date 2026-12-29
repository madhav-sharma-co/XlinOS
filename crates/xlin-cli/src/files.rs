// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `xlin file edit` and `xlin file replace`: changing system files with a SUR session.
//!
//! The editor runs as the user, on a private copy; it never runs as root. Only the finished text goes to the
//! helper, which checks the SUR session and the file name again and replaces the file.

use crate::privileged;
use std::fs;
use std::io::Write;
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt};
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::{SystemTime, UNIX_EPOCH};
use xlin_core::privilege::{self, Op, Request, Response, MAX_FILE_BYTES, NEW_FILE_TAG};
use xlin_core::Error;

/// The absolute name of the file, checked before anything is sent.
fn full_name(path: &str) -> Result<String, Error> {
    let full = if path.starts_with('/') {
        path.to_string()
    } else {
        std::env::current_dir()
            .map(|d| format!("{}/{path}", d.display()))
            .map_err(|e| Error::Failed(format!("cannot tell the current directory: {e}")))?
    };
    privilege::check_system_path(&full).map_err(Error::Failed)?;
    Ok(full)
}

/// The current content of the file (`None`: it does not exist), or the helper's refusal.
fn fetch(path: &str) -> Result<Result<Option<String>, Response>, Error> {
    Ok(
        match privileged::send(&Request::Op(Op::FileRead(path.to_string())), None)? {
            Response::Ok(body) => Ok(body.strip_prefix("present\n").map(str::to_string)),
            refused => Err(refused),
        },
    )
}

fn store(path: &str, old: Option<&str>, new: &[u8]) -> Result<Response, Error> {
    let base = old.map_or(NEW_FILE_TAG.to_string(), |o| {
        privilege::content_tag(o.as_bytes())
    });
    let op = Op::file_write(path, &base).map_err(Error::Failed)?;
    privileged::send_content(&Request::Op(op), new)
}

fn read_limited(path: &Path) -> Result<Vec<u8>, Error> {
    let io = |source| Error::Io {
        path: path.display().to_string(),
        source,
    };
    if fs::metadata(path).map_err(io)?.len() > MAX_FILE_BYTES as u64 {
        return Err(Error::Failed(format!(
            "{} is larger than {} KiB",
            path.display(),
            MAX_FILE_BYTES / 1024
        )));
    }
    fs::read(path).map_err(io)
}

/// A new directory only this user can enter, holding a copy of the file under its own name.
fn private_copy(name: &str, content: &str) -> Result<(PathBuf, PathBuf), Error> {
    let base = std::env::var_os("XDG_RUNTIME_DIR")
        .map(PathBuf::from)
        .filter(|d| d.is_dir())
        .unwrap_or_else(std::env::temp_dir);
    let unique = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_nanos());
    let dir = base.join(format!("xlin-edit-{}-{unique}", std::process::id()));
    let io = |path: &Path, source| Error::Io {
        path: path.display().to_string(),
        source,
    };
    fs::DirBuilder::new()
        .mode(0o700)
        .create(&dir)
        .map_err(|e| io(&dir, e))?;
    let file = dir.join(Path::new(name).file_name().unwrap_or_default());
    fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(&file)
        .and_then(|mut f| f.write_all(content.as_bytes()))
        .map_err(|e| io(&file, e))?;
    Ok((dir, file))
}

/// Runs `$VISUAL` or `$EDITOR` on the file, as the user; without either, `nano`, or `vi` if there is no `nano`.
fn run_editor(file: &Path) -> Result<(), Error> {
    let chosen = ["VISUAL", "EDITOR"]
        .iter()
        .find_map(|k| std::env::var(k).ok().filter(|v| !v.trim().is_empty()));
    let line = chosen.clone().unwrap_or_else(|| "nano".to_string());
    let mut words = line.split_whitespace();
    let program = words.next().unwrap_or("nano");
    let mut status = Command::new(program).args(words).arg(file).status();
    let missing = matches!(&status, Err(e) if e.kind() == std::io::ErrorKind::NotFound);
    if missing && chosen.is_none() {
        status = Command::new("vi").arg(file).status();
    }
    let status =
        status.map_err(|e| Error::Failed(format!("cannot start the editor '{program}': {e}")))?;
    if status.success() {
        Ok(())
    } else {
        Err(Error::Failed(format!(
            "the editor '{program}' ended with an error, so nothing was changed"
        )))
    }
}

pub fn edit(path: &str) -> Result<Response, Error> {
    let path = full_name(path)?;
    let old = match fetch(&path)? {
        Ok(old) => old,
        Err(refused) => return Ok(refused),
    };
    let before = old.as_deref().unwrap_or_default();
    let (dir, copy) = private_copy(&path, before)?;
    let edited = run_editor(&copy).and_then(|()| read_limited(&copy));
    let new = match edited {
        Ok(new) => new,
        Err(e) => {
            let _ = fs::remove_dir_all(&dir);
            return Err(e);
        }
    };
    if new == before.as_bytes() {
        let _ = fs::remove_dir_all(&dir);
        return Ok(Response::Ok("No changes.\n".to_string()));
    }
    let answer = store(&path, old.as_deref(), &new);
    if matches!(answer, Ok(Response::Ok(_))) {
        let _ = fs::remove_dir_all(&dir);
    } else {
        // for example the SUR session ran out while editing: keep the work
        eprintln!(
            "xlin: your text was not saved. It is kept in {}\n\
             xlin: to save it: xlin sur login, then xlin file replace {path} {}",
            copy.display(),
            copy.display()
        );
    }
    answer
}

pub fn replace(path: &str, source: &str) -> Result<Response, Error> {
    let path = full_name(path)?;
    let new = read_limited(Path::new(source))?;
    match fetch(&path)? {
        Ok(old) => store(&path, old.as_deref(), &new),
        Err(refused) => Ok(refused),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::MetadataExt;

    #[test]
    fn names_are_completed_and_checked() {
        assert_eq!(full_name("/etc/hosts").unwrap(), "/etc/hosts");
        assert!(full_name("/etc/shadow").is_err());
        assert!(full_name("somewhere/else").is_err());
    }

    #[test]
    fn the_copy_is_private() {
        let (dir, file) = private_copy("/etc/hosts", "x\n").unwrap();
        assert_eq!(file.file_name().unwrap(), "hosts");
        assert_eq!(fs::metadata(&dir).unwrap().mode() & 0o777, 0o700);
        assert_eq!(fs::metadata(&file).unwrap().mode() & 0o777, 0o600);
        assert_eq!(read_limited(&file).unwrap(), b"x\n");
        fs::remove_dir_all(dir).unwrap();
    }
}
