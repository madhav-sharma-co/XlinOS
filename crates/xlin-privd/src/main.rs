// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `xlin-privd`: the privileged helper of XlinOS.
//!
//! systemd starts one copy of this program, as root, for every connection to `/run/xlin/privd.sock`
//! (`Accept=yes`). It never listens by itself, so it cannot be started from a terminal. For each
//! connection it:
//!
//! 1. asks the kernel who is calling (`SO_PEERCRED`) and believes nothing the caller says about identity;
//! 2. reads one small request (see `xlin_core::privilege`);
//! 3. for a login, checks the password with PAM (`xlin-sus` for a `sus-NAME` credential account,
//!    `xlin-sur` for the `sur` credential account) and, if it is right, writes a root-owned session
//!    file that expires after 15 minutes;
//! 4. for an operation, requires a live session of the right level and runs the fixed program (or, for
//!    `file-read` and `file-write`, reads or replaces one checked system file, see `files`);
//! 5. logs what happened to the journal. A password is never logged.

#![deny(unsafe_op_in_unsafe_fn)]

mod ffi;
mod files;
mod ops;

use std::fs;
use std::io::{Read, Write};
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt};
use std::path::Path;
use std::time::Duration;
use xlin_core::privilege::{
    self, Level, Op, Request, Response, ADMIN_GROUP, MAX_FILE_BYTES, MAX_REQUEST_BYTES,
    SESSION_DIR, SESSION_SECONDS,
};
use xlin_core::{user, Root};

/// A caller that cannot finish sending a request in this time is dropped.
const READ_TIMEOUT: Duration = Duration::from_secs(10);
/// How long a failed login is delayed, to slow down guessing (on top of PAM's lockout).
const FAILED_LOGIN_DELAY: Duration = Duration::from_secs(1);

/// Who is calling, as the kernel and `/etc/passwd` say.
struct Caller {
    uid: u32,
    name: String,
    is_admin: bool,
}

/// Makes a value safe to put in a log line.
fn safe(text: &str) -> String {
    text.chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || matches!(c, '_' | '-' | '.') {
                c
            } else {
                '?'
            }
        })
        .collect()
}

fn log(event: &str, caller: &Caller, extra: &str) {
    eprintln!(
        "xlin-privd: event={event} uid={} user={} {extra}",
        caller.uid,
        safe(&caller.name)
    );
}

fn identify(uid: u32) -> Result<Caller, String> {
    let root = Root::host();
    let accounts = user::passwd(&root).map_err(|e| e.to_string())?;
    let groups = user::group(&root).map_err(|e| e.to_string())?;
    let account = accounts
        .iter()
        .find(|a| a.uid == uid)
        .ok_or_else(|| format!("no account for user number {uid}"))?;
    let is_admin = groups.iter().any(|g| {
        g.name == ADMIN_GROUP && (g.gid == account.gid || g.members.contains(&account.name))
    });
    Ok(Caller {
        uid,
        name: account.name.clone(),
        is_admin,
    })
}

/// Reads the request: two text lines and, for a login, a password line, or, for a `file-write`, the new content.
/// The password or content is returned separately.
fn read_request(stream: &mut impl Read) -> Result<(Request, Option<Vec<u8>>), String> {
    let limit = MAX_REQUEST_BYTES + MAX_FILE_BYTES;
    let mut raw = Vec::new();
    stream
        .take((limit + 1) as u64)
        .read_to_end(&mut raw)
        .map_err(|e| format!("cannot read the request: {e}"))?;
    let mut parts = raw.splitn(3, |b| *b == b'\n');
    let protocol = parts.next().unwrap_or_default();
    let command = parts.next().unwrap_or_default();
    let rest = parts.next();
    // Only a file-write may be longer than a short request.
    let is_write = command.starts_with(b"OP file-write ");
    let head = protocol.len() + command.len() + 2;
    let too_large = if is_write {
        head > MAX_REQUEST_BYTES || rest.map_or(0, <[u8]>::len) > MAX_FILE_BYTES
    } else {
        raw.len() > MAX_REQUEST_BYTES
    };
    if too_large {
        raw.fill(0);
        return Err("the request is too large".to_string());
    }
    let parsed = match (std::str::from_utf8(protocol), std::str::from_utf8(command)) {
        (Ok(p), Ok(c)) => Request::parse(p, c),
        _ => Err("the request is not text".to_string()),
    };
    if is_write {
        let content = rest.unwrap_or_default().to_vec();
        return parsed.map(|request| (request, Some(content)));
    }
    let password = rest.map(|r| r.split(|b| *b == b'\n').next().unwrap_or_default().to_vec());
    // Everything after the password line is ignored; the password must not be copied anywhere else.
    raw.fill(0);
    let request = parsed?;
    match (&request, password) {
        (Request::Login(_), Some(p)) if !p.is_empty() => Ok((request, Some(p))),
        (Request::Login(_), _) => Err("a login needs a password".to_string()),
        (_, Some(mut p)) => {
            p.fill(0);
            if request == Request::Status || matches!(request, Request::Op(_) | Request::Logout(_))
            {
                Ok((request, None))
            } else {
                Err("unexpected data in the request".to_string())
            }
        }
        (_, None) => Ok((request, None)),
    }
}

fn write_session(caller: &Caller, level: Level) -> Result<u64, String> {
    let dir = Path::new(SESSION_DIR);
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o755)
        .create(dir)
        .map_err(|e| format!("cannot create {SESSION_DIR}: {e}"))?;
    let expires = privilege::now() + SESSION_SECONDS;
    let name = privilege::session_file(caller.uid, level);
    let final_path = Path::new(&name);
    let temporary = dir.join(format!("{}.{}.tmp", caller.uid, level.name()));
    let _ = fs::remove_file(&temporary);
    let mut file = fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o644)
        .open(&temporary)
        .map_err(|e| format!("cannot write the session: {e}"))?;
    file.write_all(privilege::session_text(expires).as_bytes())
        .and_then(|()| file.sync_all())
        .map_err(|e| format!("cannot write the session: {e}"))?;
    fs::rename(&temporary, final_path).map_err(|e| format!("cannot write the session: {e}"))?;
    Ok(expires)
}

fn login(caller: &Caller, level: Level, password: Vec<u8>) -> Response {
    if !caller.is_admin {
        log(
            "login",
            caller,
            &format!(
                "level={} result=denied reason=not-in-{ADMIN_GROUP}",
                level.name()
            ),
        );
        std::thread::sleep(FAILED_LOGIN_DELAY);
        return Response::Denied(format!("you are not a member of the {ADMIN_GROUP} group"));
    }
    let (service, account) = match level {
        Level::Sus => ("xlin-sus", format!("sus-{}", caller.name)),
        Level::Sur => ("xlin-sur", "sur".to_string()),
    };
    match ffi::authenticate(service, &account, password) {
        Ok(()) => match write_session(caller, level) {
            Ok(_) => {
                log(
                    "login",
                    caller,
                    &format!("level={} result=ok", level.name()),
                );
                Response::Ok(format!(
                    "{} session started; it lasts {} minutes.\n",
                    level.name().to_uppercase(),
                    SESSION_SECONDS / 60
                ))
            }
            Err(e) => {
                log(
                    "login",
                    caller,
                    &format!("level={} result=error", level.name()),
                );
                Response::Error(e)
            }
        },
        Err(code) => {
            log(
                "login",
                caller,
                &format!("level={} result=denied reason=pam-{code}", level.name()),
            );
            std::thread::sleep(FAILED_LOGIN_DELAY);
            Response::Denied("wrong credential, or the account is locked for a while".to_string())
        }
    }
}

fn logout(caller: &Caller, level: Level) -> Response {
    let name = privilege::session_file(caller.uid, level);
    match fs::remove_file(&name) {
        Ok(()) => {
            log(
                "logout",
                caller,
                &format!("level={} result=ok", level.name()),
            );
            Response::Ok(format!("{} session ended.\n", level.name().to_uppercase()))
        }
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Response::Ok(format!(
            "There was no {} session.\n",
            level.name().to_uppercase()
        )),
        Err(e) => Response::Error(format!("cannot end the session: {e}")),
    }
}

/// Refuses an operation the caller has no live session for.
fn authorize(caller: &Caller, op: &Op) -> Result<(), Response> {
    let needed = op.required_level();
    let at = privilege::now();
    let root = Root::host();
    let has = |level| privilege::session_remaining(&root, caller.uid, level, at).is_some();
    // A SUR session may do everything a SUS session may; a SUS session may not do SUR operations.
    let allowed = caller.is_admin && (has(Level::Sur) || (needed == Level::Sus && has(Level::Sus)));
    if !allowed {
        log(
            "operation",
            caller,
            &format!("op={op:?} needs={} result=denied", needed.name()),
        );
        return Err(Response::Denied(format!(
            "this needs an active {} session. Start one with: xlin {} login",
            needed.name().to_uppercase(),
            needed.name()
        )));
    }
    Ok(())
}

/// A package change: its output is sent while it runs, so the answer starts with `OK` and ends with the exit code.
fn operate_streaming(
    caller: &Caller,
    op: &Op,
    stream: &mut std::os::unix::net::UnixStream,
) -> Result<(), String> {
    if let Err(refusal) = authorize(caller, op) {
        return stream
            .write_all(refusal.to_wire().as_bytes())
            .map_err(|e| e.to_string());
    }
    stream.write_all(b"OK\n").map_err(|e| e.to_string())?;
    let output = stream.try_clone().map_err(|e| e.to_string())?;
    let code = match ops::run_streaming(op, output.into()) {
        Ok(code) => code,
        Err(why) => {
            let _ = stream.write_all(format!("{why}\n").as_bytes());
            1
        }
    };
    log("operation", caller, &format!("op={op:?} result={code}"));
    stream
        .write_all(format!("\n{}{code}\n", privilege::EXIT_TRAILER).as_bytes())
        .map_err(|e| e.to_string())
}

fn operate(caller: &Caller, op: &Op, content: &[u8]) -> Response {
    if let Err(refusal) = authorize(caller, op) {
        return refusal;
    }
    let done = match op {
        Op::FileRead(path) => files::read(path.as_ref(), &files::Places::host()),
        Op::FileWrite { path, base } => {
            files::write(path.as_ref(), base, content, &files::Places::host())
        }
        _ => ops::run(op),
    };
    match done {
        Ok(text) => {
            log("operation", caller, &format!("op={op:?} result=ok"));
            Response::Ok(text)
        }
        Err(e) => {
            log("operation", caller, &format!("op={op:?} result=failed"));
            Response::Error(e)
        }
    }
}

fn status(caller: &Caller) -> Response {
    let at = privilege::now();
    let root = Root::host();
    let line = |level: Level| match privilege::session_remaining(&root, caller.uid, level, at) {
        Some(s) => format!("{}: active, {} s left\n", level.name(), s),
        None => format!("{}: inactive\n", level.name()),
    };
    Response::Ok(format!("{}{}", line(Level::Sus), line(Level::Sur)))
}

fn run() -> Result<(), String> {
    let (mut stream, uid) = ffi::connection()?;
    stream
        .set_read_timeout(Some(READ_TIMEOUT))
        .map_err(|e| e.to_string())?;
    let caller = identify(uid)?;
    let request = read_request(&mut stream);
    if let Ok((Request::Op(op), _)) = &request {
        if ops::is_streaming(op) {
            return operate_streaming(&caller, op, &mut stream);
        }
    }
    let response = match request {
        Err(why) => Response::Error(why),
        Ok((request, data)) => match request {
            Request::Login(level) => login(&caller, level, data.unwrap_or_default()),
            Request::Logout(level) => logout(&caller, level),
            Request::Status => status(&caller),
            Request::Op(op) => operate(&caller, &op, &data.unwrap_or_default()),
        },
    };
    stream
        .write_all(response.to_wire().as_bytes())
        .map_err(|e| e.to_string())
}

fn main() {
    if let Err(why) = run() {
        eprintln!("xlin-privd: event=error {}", safe(&why));
        std::process::exit(1);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn parse(text: &[u8]) -> Result<(Request, Option<Vec<u8>>), String> {
        read_request(&mut std::io::Cursor::new(text.to_vec()))
    }

    #[test]
    fn a_login_carries_its_password_separately() {
        let (request, password) = parse(b"XLIN-PRIV 1\nLOGIN sus\nhunter2\n").unwrap();
        assert_eq!(request, Request::Login(Level::Sus));
        assert_eq!(password.as_deref(), Some(&b"hunter2"[..]));
    }

    #[test]
    fn a_login_without_a_password_is_refused() {
        assert!(parse(b"XLIN-PRIV 1\nLOGIN sus\n").is_err());
        assert!(parse(b"XLIN-PRIV 1\nLOGIN sus\n\n").is_err());
    }

    #[test]
    fn other_requests_carry_no_password() {
        let (request, password) = parse(b"XLIN-PRIV 1\nSTATUS\n").unwrap();
        assert_eq!((request, password), (Request::Status, None));
        let (_, password) = parse(b"XLIN-PRIV 1\nSTATUS\nignored\n").unwrap();
        assert_eq!(password, None);
    }

    #[test]
    fn bad_and_oversized_requests_are_refused() {
        assert!(parse(b"").is_err());
        assert!(parse(b"XLIN-PRIV 9\nSTATUS\n").is_err());
        assert!(parse(b"XLIN-PRIV 1\nOP service-restart x;y\n").is_err());
        assert!(parse(&[0xff, 0xfe, b'\n', b'\n']).is_err());
        let mut big = b"XLIN-PRIV 1\nLOGIN sus\n".to_vec();
        big.extend(std::iter::repeat_n(b'a', MAX_REQUEST_BYTES));
        assert!(parse(&big).is_err());
    }

    #[test]
    fn a_file_write_carries_its_content_unchanged_and_bounded() {
        let head = b"XLIN-PRIV 1\nOP file-write /etc/hosts new\n";
        for content in [&b""[..], b"a\nb\n\n", &[b'x'; 5000]] {
            let (request, data) = parse(&[head, content].concat()).unwrap();
            assert!(matches!(request, Request::Op(Op::FileWrite { .. })));
            assert_eq!(data.as_deref(), Some(content));
        }
        assert!(parse(&[&head[..], &vec![b'x'; MAX_FILE_BYTES + 1]].concat()).is_err());
        assert!(parse(b"XLIN-PRIV 1\nOP file-write /etc/shadow new\nx").is_err());
    }

    #[test]
    fn log_values_cannot_inject_lines() {
        assert_eq!(safe("a b\nevent=login"), "a?b?event?login");
    }
}
