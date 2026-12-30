// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The client side of the privileged helper: sends one request over the helper's Unix socket and reads the answer.
//!
//! `xlin` is never setuid and never root because of this module. The helper decides, from the kernel's
//! view of who is calling, whether a request is allowed. A password is read here only to be forwarded
//! on the socket; it is never put in a command line, an environment variable, a file or a log.

use std::io::{self, BufRead, IsTerminal, Read, Write};
use std::os::unix::net::UnixStream;
use std::process::{Command, Stdio};
use std::time::Duration;
use xlin_core::privilege::{self, Op, Request, Response};
use xlin_core::Error;

/// The most output accepted from the helper (about 200 journal lines fit easily).
const MAX_ANSWER_BYTES: u64 = 1024 * 1024;
/// The longest password accepted (the helper enforces the same limit).
const MAX_PASSWORD_BYTES: usize = 512;

/// Sends `request` (with `password` for a login) to the helper and returns its answer.
pub fn send(request: &Request, password: Option<Vec<u8>>) -> Result<Response, Error> {
    exchange(request, password, None)
}

/// Sends an operation whose answer is streamed while it runs (the package operations). The caller reads
/// the answer from the returned stream; there is no time limit, an installation can take long.
pub fn start(op: Op) -> Result<UnixStream, Error> {
    let mut stream = connect()?;
    let io_error =
        |e: io::Error| Error::Failed(format!("cannot talk to the privileged helper: {e}"));
    stream
        .write_all(Request::Op(op).head().as_bytes())
        .map_err(io_error)?;
    stream
        .shutdown(std::net::Shutdown::Write)
        .map_err(io_error)?;
    Ok(stream)
}

/// Sends a `file-write` request followed by the new content of the file.
pub fn send_content(request: &Request, content: &[u8]) -> Result<Response, Error> {
    exchange(request, None, Some(content))
}

fn connect() -> Result<UnixStream, Error> {
    UnixStream::connect(privilege::SOCKET_PATH).map_err(|e| match e.kind() {
        io::ErrorKind::NotFound | io::ErrorKind::ConnectionRefused => Error::Unsupported(
            "the privileged helper is not running on this system (xlin-privd.socket)".to_string(),
        ),
        io::ErrorKind::PermissionDenied => Error::PermissionDenied {
            path: privilege::SOCKET_PATH.to_string(),
        },
        _ => Error::Io {
            path: privilege::SOCKET_PATH.to_string(),
            source: e,
        },
    })
}

fn exchange(
    request: &Request,
    password: Option<Vec<u8>>,
    content: Option<&[u8]>,
) -> Result<Response, Error> {
    let mut stream = connect()?;
    let io_error =
        |e: io::Error| Error::Failed(format!("cannot talk to the privileged helper: {e}"));
    stream
        .set_read_timeout(Some(Duration::from_secs(60)))
        .map_err(io_error)?;
    stream
        .write_all(request.head().as_bytes())
        .map_err(io_error)?;
    if let Some(mut password) = password {
        let sent = stream
            .write_all(&password)
            .and_then(|()| stream.write_all(b"\n"));
        password.fill(0);
        sent.map_err(io_error)?;
    }
    if let Some(content) = content {
        stream.write_all(content).map_err(io_error)?;
    }
    stream
        .shutdown(std::net::Shutdown::Write)
        .map_err(io_error)?;
    let mut answer = Vec::new();
    stream
        .take(MAX_ANSWER_BYTES)
        .read_to_end(&mut answer)
        .map_err(io_error)?;
    Ok(Response::from_wire(&String::from_utf8_lossy(&answer)))
}

/// Reads a password: one line from standard input with `--password-stdin`, otherwise from the terminal
/// with echo switched off. Refuses when there is no terminal and `--password-stdin` was not given.
pub fn read_password(level_name: &str, from_stdin: bool) -> Result<Vec<u8>, Error> {
    let line = if from_stdin {
        read_line(&mut io::stdin().lock())?
    } else {
        if !io::stdin().is_terminal() {
            return Err(Error::Failed(
                "no terminal to ask for the password; pipe it with --password-stdin".to_string(),
            ));
        }
        eprint!("{} password: ", level_name.to_uppercase());
        let _ = io::stderr().flush();
        // `stty` switches echo off for the terminal on standard input, and back on afterwards.
        let echo_off = Command::new("stty")
            .arg("-echo")
            .stdin(Stdio::inherit())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .is_ok_and(|s| s.success());
        let line = read_line(&mut io::stdin().lock());
        if echo_off {
            let _ = Command::new("stty")
                .arg("echo")
                .stdin(Stdio::inherit())
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
        }
        eprintln!();
        line?
    };
    if line.is_empty() {
        return Err(Error::Failed("no password was entered".to_string()));
    }
    Ok(line)
}

fn read_line(input: &mut impl BufRead) -> Result<Vec<u8>, Error> {
    let mut line = Vec::new();
    input
        .take(MAX_PASSWORD_BYTES as u64 + 1)
        .read_until(b'\n', &mut line)
        .map_err(|e| Error::Failed(format!("cannot read the password: {e}")))?;
    while matches!(line.last(), Some(b'\n' | b'\r')) {
        line.pop();
    }
    if line.len() > MAX_PASSWORD_BYTES || line.contains(&0) {
        line.fill(0);
        return Err(Error::Failed(
            "the password is too long or contains a NUL byte".to_string(),
        ));
    }
    Ok(line)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;

    #[test]
    fn a_password_line_loses_its_newline_only() {
        assert_eq!(
            read_line(&mut Cursor::new(b"secret\n".to_vec())).unwrap(),
            b"secret"
        );
        assert_eq!(
            read_line(&mut Cursor::new(b"se cret\r\n".to_vec())).unwrap(),
            b"se cret"
        );
        assert_eq!(read_line(&mut Cursor::new(b"".to_vec())).unwrap(), b"");
    }

    #[test]
    fn a_huge_or_nul_password_is_refused() {
        let big = vec![b'a'; MAX_PASSWORD_BYTES + 5];
        assert!(read_line(&mut Cursor::new(big)).is_err());
        assert!(read_line(&mut Cursor::new(b"a\0b\n".to_vec())).is_err());
    }
}
