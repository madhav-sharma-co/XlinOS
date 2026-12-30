// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The privilege model: levels, the request protocol spoken with the privileged helper, session files
//! and the prompt symbol.
//!
//! Decisions (see `docs/SECURITY-ARCHITECTURE.md`):
//! * Normal user `❯`, SUS administrator `◆`, SUR root `!`.
//! * `xlin` itself never has extra rights. Privileged work is done by `xlin-privd`, a root service that
//!   the user reaches through a Unix socket; the kernel tells it who is calling (SO_PEERCRED).
//! * An elevation is a root-owned session file under `/run/xlin/sessions`, valid for 15 minutes.
//!   Only the helper can create it, so the prompt symbol cannot be forged with an environment variable.
//!
//! Nothing here handles a password: the client forwards it to the helper and forgets it.

use crate::Root;
use std::os::unix::fs::MetadataExt;
use std::time::{SystemTime, UNIX_EPOCH};

/// The helper's socket.
pub const SOCKET_PATH: &str = "/run/xlin/privd.sock";
/// Directory of session files (root-owned, mode 0755).
pub const SESSION_DIR: &str = "/run/xlin/sessions";
/// Members of this group may try to log in to SUS and SUR.
pub const ADMIN_GROUP: &str = "xlin-admin";
/// How long an elevation lasts (decision S3).
pub const SESSION_SECONDS: u64 = 15 * 60;
/// The first line of every request.
pub const PROTOCOL: &str = "XLIN-PRIV 1";
/// A request is never larger than this, so a hostile client cannot make the helper read forever.
pub const MAX_REQUEST_BYTES: usize = 1024;
/// The largest file `xlin file edit` reads or writes. Its content follows the request of a `file-write`.
pub const MAX_FILE_BYTES: usize = 256 * 1024;
/// The directories whose files SUR may edit with `xlin file`.
pub const EDITABLE_DIRS: [&str; 3] = ["/etc/", "/boot/", "/usr/local/"];
/// Files that decide who the accounts are and how SUS and SUR are checked. `xlin file` refuses them: editing them
/// by hand would get around the rules for `sur` and the last administrator. The account commands change accounts.
/// (This guards against mistakes; SUR is root and could get around it.)
const PROTECTED_FILES: [&str; 14] = [
    "/etc/passwd",
    "/etc/passwd-",
    "/etc/shadow",
    "/etc/shadow-",
    "/etc/group",
    "/etc/group-",
    "/etc/gshadow",
    "/etc/gshadow-",
    "/etc/subuid",
    "/etc/subuid-",
    "/etc/subgid",
    "/etc/subgid-",
    "/etc/pam.d/xlin-sus",
    "/etc/pam.d/xlin-sur",
];

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Level {
    Sus,
    Sur,
}

impl Level {
    pub fn name(self) -> &'static str {
        match self {
            Level::Sus => "sus",
            Level::Sur => "sur",
        }
    }

    pub fn parse(text: &str) -> Option<Level> {
        match text {
            "sus" => Some(Level::Sus),
            "sur" => Some(Level::Sur),
            _ => None,
        }
    }
}

/// What the prompt shows.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PromptLevel {
    User,
    Sus,
    Sur,
}

impl PromptLevel {
    pub fn symbol(self) -> &'static str {
        match self {
            PromptLevel::User => "❯",
            PromptLevel::Sus => "◆",
            PromptLevel::Sur => "!",
        }
    }

    /// The symbol for a terminal or locale that cannot show the real ones.
    pub fn ascii(self) -> &'static str {
        match self {
            PromptLevel::User => ">",
            PromptLevel::Sus => "+",
            PromptLevel::Sur => "!",
        }
    }

    pub fn name(self) -> &'static str {
        match self {
            PromptLevel::User => "user",
            PromptLevel::Sus => "sus",
            PromptLevel::Sur => "sur",
        }
    }
}

// ---------------------------------------------------------------- validated names

/// A systemd service name without the `.service` suffix, or with it.
pub fn valid_unit(name: &str) -> bool {
    let base = name.strip_suffix(".service").unwrap_or(name);
    !base.is_empty()
        && base.len() <= 64
        && !base.starts_with(['-', '.'])
        && !base.contains("..")
        && base
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'.' | b'@' | b'-'))
}

/// An ordinary account name. The names `xlin` uses for credentials (`sus-NAME`, `sur`) and `root` are refused.
pub fn valid_account(name: &str) -> bool {
    let mut bytes = name.bytes();
    let first_ok = bytes
        .next()
        .is_some_and(|b| b.is_ascii_lowercase() || b == b'_');
    first_ok
        && name.len() <= 32
        && bytes.all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || matches!(b, b'_' | b'-'))
        && name != "root"
        && name != "sur"
        && !name.starts_with("sus-")
}

pub fn valid_hostname(name: &str) -> bool {
    !name.is_empty()
        && name.len() <= 63
        && !name.starts_with('-')
        && !name.ends_with('-')
        && name
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-')
}

/// Checks that `path` names a system file that `xlin file` may touch. The path must be absolute and plain
/// (no `.`, `..`, empty parts or unusual characters), so that the same file cannot be spelled a second way.
pub fn check_system_path(path: &str) -> Result<(), String> {
    let plain = path.len() <= 512
        && path.strip_prefix('/').is_some_and(|rest| {
            rest.split('/').all(|part| {
                !matches!(part, "" | "." | "..")
                    && part.bytes().all(|b| {
                        b.is_ascii_alphanumeric()
                            || matches!(b, b'_' | b'.' | b'@' | b'+' | b':' | b',' | b'=' | b'-')
                    })
            })
        });
    if !plain {
        return Err(format!("'{path}' is not a plain absolute file name"));
    }
    if !EDITABLE_DIRS.iter().any(|d| path.starts_with(d)) {
        return Err(format!(
            "only files under /etc, /boot and /usr/local can be edited this way, not {path}"
        ));
    }
    if PROTECTED_FILES.contains(&path) {
        return Err(format!(
            "{path} is protected. Accounts are changed with 'xlin user'; SUS and SUR rules cannot be edited"
        ));
    }
    Ok(())
}

/// A short fingerprint of a file's content (FNV-1a), used to notice that a file changed while it was being edited.
/// It guards against accidents, not against an attacker.
pub fn content_tag(content: &[u8]) -> String {
    let hash = content.iter().fold(0xcbf2_9ce4_8422_2325_u64, |h, b| {
        (h ^ u64::from(*b)).wrapping_mul(0x0100_0000_01b3)
    });
    format!("{hash:016x}")
}

/// The tag meaning "the file did not exist".
pub const NEW_FILE_TAG: &str = "new";

fn valid_tag(tag: &str) -> bool {
    tag == NEW_FILE_TAG || (tag.len() == 16 && tag.bytes().all(|b| b.is_ascii_hexdigit()))
}

// ---------------------------------------------------------------- operations

/// The privileged operations. The helper runs fixed programs with checked arguments, never a shell.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Op {
    ServiceStart(String),
    ServiceStop(String),
    ServiceRestart(String),
    LogShow(Option<String>),
    UserCreate(String),
    UserLock(String),
    HostnameSet(String),
    UserDelete(String),
    SystemReboot,
    SystemShutdown,
    FileRead(String),
    /// Replaces a file. `base` is the tag of the content it replaces; the new content follows the request.
    FileWrite {
        path: String,
        base: String,
    },
    /// Package changes. The names are joined with commas and each is checked by `valid_package`.
    PackageInstall(String),
    PackageRemove(String),
    PackageRefresh,
    PackageUpgrade,
}

/// The line that ends a streamed answer, followed by the exit code.
pub const EXIT_TRAILER: &str = "XLIN-EXIT ";

/// A package name, never an option or a path.
pub fn valid_package(name: &str) -> bool {
    !name.is_empty()
        && name.len() <= 128
        && !name.starts_with(['-', '.'])
        && name
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"@._+-".contains(&b))
}

impl Op {
    /// The lowest level that may do this (decision S8: SUS has a short list, everything
    /// else is SUR). Package changes are on the SUS side: the design gives them to `xpm` with SUS.
    pub fn required_level(&self) -> Level {
        match self {
            Op::UserDelete(_)
            | Op::SystemReboot
            | Op::SystemShutdown
            | Op::FileRead(_)
            | Op::FileWrite { .. } => Level::Sur,
            _ => Level::Sus,
        }
    }

    fn word(&self) -> &'static str {
        match self {
            Op::ServiceStart(_) => "service-start",
            Op::ServiceStop(_) => "service-stop",
            Op::ServiceRestart(_) => "service-restart",
            Op::LogShow(_) => "log-show",
            Op::UserCreate(_) => "user-create",
            Op::UserLock(_) => "user-lock",
            Op::HostnameSet(_) => "hostname-set",
            Op::UserDelete(_) => "user-delete",
            Op::SystemReboot => "system-reboot",
            Op::SystemShutdown => "system-shutdown",
            Op::FileRead(_) => "file-read",
            Op::FileWrite { .. } => "file-write",
            Op::PackageInstall(_) => "package-install",
            Op::PackageRemove(_) => "package-remove",
            Op::PackageRefresh => "package-refresh",
            Op::PackageUpgrade => "package-upgrade",
        }
    }

    fn argument(&self) -> Option<&str> {
        match self {
            Op::ServiceStart(a)
            | Op::ServiceStop(a)
            | Op::ServiceRestart(a)
            | Op::UserCreate(a)
            | Op::UserLock(a)
            | Op::HostnameSet(a)
            | Op::UserDelete(a)
            | Op::PackageInstall(a)
            | Op::PackageRemove(a) => Some(a),
            Op::LogShow(a) => a.as_deref(),
            Op::SystemReboot | Op::SystemShutdown | Op::PackageRefresh | Op::PackageUpgrade => None,
            Op::FileRead(path) | Op::FileWrite { path, .. } => Some(path),
        }
    }

    /// Builds a `file-write` operation from its two checked arguments.
    pub fn file_write(path: &str, base: &str) -> Result<Op, String> {
        check_system_path(path)?;
        if !valid_tag(base) {
            return Err("file-write needs the tag of the old content".to_string());
        }
        Ok(Op::FileWrite {
            path: path.to_string(),
            base: base.to_string(),
        })
    }

    /// Checks the argument and builds the operation. Used by the client and again by the helper.
    pub fn parse(word: &str, argument: Option<&str>) -> Result<Op, String> {
        let need = |what: &str| -> Result<String, String> {
            argument
                .map(str::to_string)
                .ok_or_else(|| format!("{word} needs {what}"))
        };
        let checked = |ok: bool, what: &str, value: &str| -> Result<(), String> {
            if ok {
                Ok(())
            } else {
                Err(format!("'{value}' is not a valid {what}"))
            }
        };
        match word {
            "service-start" | "service-stop" | "service-restart" => {
                let unit = need("a service name")?;
                checked(valid_unit(&unit), "service name", &unit)?;
                Ok(match word {
                    "service-start" => Op::ServiceStart(unit),
                    "service-stop" => Op::ServiceStop(unit),
                    _ => Op::ServiceRestart(unit),
                })
            }
            "log-show" => {
                if let Some(unit) = argument {
                    checked(valid_unit(unit), "service name", unit)?;
                }
                Ok(Op::LogShow(argument.map(str::to_string)))
            }
            "user-create" | "user-lock" | "user-delete" => {
                let name = need("an account name")?;
                checked(valid_account(&name), "account name", &name)?;
                Ok(match word {
                    "user-create" => Op::UserCreate(name),
                    "user-lock" => Op::UserLock(name),
                    _ => Op::UserDelete(name),
                })
            }
            "hostname-set" => {
                let name = need("a host name")?;
                checked(valid_hostname(&name), "host name", &name)?;
                Ok(Op::HostnameSet(name))
            }
            "package-install" | "package-remove" => {
                let names = need("package names")?;
                checked(
                    names.split(',').all(valid_package),
                    "list of package names",
                    &names,
                )?;
                Ok(match word {
                    "package-install" => Op::PackageInstall(names),
                    _ => Op::PackageRemove(names),
                })
            }
            "package-refresh" | "package-upgrade" => {
                if argument.is_some() {
                    return Err(format!("{word} takes no argument"));
                }
                Ok(match word {
                    "package-refresh" => Op::PackageRefresh,
                    _ => Op::PackageUpgrade,
                })
            }
            "system-reboot" => {
                if argument.is_some() {
                    return Err("system-reboot takes no argument".to_string());
                }
                Ok(Op::SystemReboot)
            }
            "system-shutdown" => {
                if argument.is_some() {
                    return Err("system-shutdown takes no argument".to_string());
                }
                Ok(Op::SystemShutdown)
            }
            "file-read" => {
                let path = need("a file name")?;
                check_system_path(&path)?;
                Ok(Op::FileRead(path))
            }
            other => Err(format!("unknown operation '{other}'")),
        }
    }
}

// ---------------------------------------------------------------- the wire protocol

/// One request per connection: the protocol line, a command line and, for a login only, one line with the password.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Request {
    Login(Level),
    Logout(Level),
    Status,
    Op(Op),
}

impl Request {
    /// The text sent to the helper, without the password line.
    pub fn head(&self) -> String {
        let command = match self {
            Request::Login(l) => format!("LOGIN {}", l.name()),
            Request::Logout(l) => format!("LOGOUT {}", l.name()),
            Request::Status => "STATUS".to_string(),
            Request::Op(Op::FileWrite { path, base }) => format!("OP file-write {path} {base}"),
            Request::Op(op) => match op.argument() {
                Some(a) => format!("OP {} {a}", op.word()),
                None => format!("OP {}", op.word()),
            },
        };
        format!("{PROTOCOL}\n{command}\n")
    }

    /// Parses the first two lines of a request. The password line is read separately by the helper.
    pub fn parse(protocol_line: &str, command_line: &str) -> Result<Request, String> {
        if protocol_line != PROTOCOL {
            return Err("unsupported protocol".to_string());
        }
        let words: Vec<&str> = command_line.split(' ').collect();
        match words.as_slice() {
            ["LOGIN", level] => Level::parse(level)
                .map(Request::Login)
                .ok_or_else(|| "unknown level".to_string()),
            ["LOGOUT", level] => Level::parse(level)
                .map(Request::Logout)
                .ok_or_else(|| "unknown level".to_string()),
            ["STATUS"] => Ok(Request::Status),
            ["OP", word] => Op::parse(word, None).map(Request::Op),
            ["OP", "file-write", path, base] => Op::file_write(path, base).map(Request::Op),
            ["OP", word, argument] => Op::parse(word, Some(argument)).map(Request::Op),
            _ => Err("malformed request".to_string()),
        }
    }
}

/// The helper's answer: a status line (`OK`, `DENIED reason` or `ERROR reason`), then optional output.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Response {
    Ok(String),
    Denied(String),
    Error(String),
}

impl Response {
    pub fn to_wire(&self) -> String {
        match self {
            Response::Ok(body) => format!("OK\n{body}"),
            Response::Denied(why) => format!("DENIED {}\n", one_line(why)),
            Response::Error(why) => format!("ERROR {}\n", one_line(why)),
        }
    }

    pub fn from_wire(text: &str) -> Response {
        let (first, rest) = text.split_once('\n').unwrap_or((text, ""));
        match first.split_once(' ') {
            None if first == "OK" => Response::Ok(rest.to_string()),
            Some(("DENIED", why)) => Response::Denied(why.to_string()),
            Some(("ERROR", why)) => Response::Error(why.to_string()),
            _ => Response::Error("the helper sent an answer that is not understood".to_string()),
        }
    }

    /// The exit code `xlin` uses: 0 done, 3 not allowed, 1 failed.
    pub fn exit_code(&self) -> i32 {
        match self {
            Response::Ok(_) => 0,
            Response::Denied(_) => 3,
            Response::Error(_) => 1,
        }
    }
}

fn one_line(text: &str) -> String {
    text.chars()
        .map(|c| if c.is_control() { ' ' } else { c })
        .collect()
}

// ---------------------------------------------------------------- sessions and the prompt

pub fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_secs())
}

/// Relative path (inside a [`Root`]) of the session file for a user and level.
pub fn session_file(uid: u32, level: Level) -> String {
    format!("{SESSION_DIR}/{uid}.{}", level.name())
}

/// The text of a session file that expires at `expires` (seconds since 1970).
pub fn session_text(expires: u64) -> String {
    format!("expires={expires}\n")
}

pub fn parse_session(text: &str) -> Option<u64> {
    text.strip_prefix("expires=")?.trim_end().parse().ok()
}

/// Seconds left in a user's session at the given level, or `None`. The file must belong to root and
/// must not be writable by anyone else; a file that fails this is ignored, not trusted.
pub fn session_remaining(root: &Root, uid: u32, level: Level, at: u64) -> Option<u64> {
    let rel = session_file(uid, level);
    let meta = std::fs::symlink_metadata(root.path(&rel)).ok()?;
    let trusted_owner = if root.is_host() { 0 } else { meta.uid() };
    if !meta.file_type().is_file() || meta.uid() != trusted_owner || meta.mode() & 0o022 != 0 {
        return None;
    }
    let expires = parse_session(&root.read(&rel).ok()?)?;
    expires.checked_sub(at).filter(|left| *left > 0)
}

/// The level the prompt shows for a process with the given real user id and effective user id.
/// Real root, or a live SUR session, is SUR; a live SUS session is SUS; otherwise a normal user.
pub fn prompt_level(root: &Root, uid: u32, euid: u32, at: u64) -> PromptLevel {
    if euid == 0 || session_remaining(root, uid, Level::Sur, at).is_some() {
        PromptLevel::Sur
    } else if session_remaining(root, uid, Level::Sus, at).is_some() {
        PromptLevel::Sus
    } else {
        PromptLevel::User
    }
}

/// The real and effective user ids of this process, read from `/proc/self/status` (not from the environment).
pub fn own_ids(root: &Root) -> Option<(u32, u32)> {
    let status = root.read("/proc/self/status").ok()?;
    let line = status.lines().find(|l| l.starts_with("Uid:"))?;
    let mut ids = line.split_whitespace().skip(1);
    let real = ids.next()?.parse().ok()?;
    let effective = ids.next()?.parse().ok()?;
    Some((real, effective))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    use std::os::unix::fs::PermissionsExt;

    #[test]
    fn names_are_checked_strictly() {
        assert!(valid_unit("sshd") && valid_unit("getty@tty1.service"));
        for bad in ["", "-x", ".x", "a b", "a;b", "a/b", "a..b", "$(x)", "x\n"] {
            assert!(!valid_unit(bad), "{bad:?}");
        }
        assert!(!valid_unit(&"a".repeat(65)));
        assert!(valid_account("alice") && valid_account("_svc-1"));
        for bad in [
            "",
            "Alice",
            "1a",
            "a b",
            "root",
            "sur",
            "sus-alice",
            "a:b",
            "a.b",
        ] {
            assert!(!valid_account(bad), "{bad:?}");
        }
        assert!(!valid_account(&"a".repeat(33)));
        assert!(valid_hostname("xlin-1") && !valid_hostname("-x") && !valid_hostname("x-"));
        assert!(!valid_hostname("X") && !valid_hostname("a.b") && !valid_hostname(""));
    }

    #[test]
    fn every_operation_round_trips_through_the_wire_format() {
        let ops = [
            Op::ServiceStart("sshd".into()),
            Op::ServiceStop("sshd".into()),
            Op::ServiceRestart("getty@tty1".into()),
            Op::LogShow(None),
            Op::LogShow(Some("sshd".into())),
            Op::UserCreate("alice".into()),
            Op::UserLock("alice".into()),
            Op::HostnameSet("xlin".into()),
            Op::UserDelete("alice".into()),
            Op::SystemReboot,
            Op::SystemShutdown,
            Op::FileRead("/etc/hosts".into()),
            Op::file_write("/etc/hosts", NEW_FILE_TAG).unwrap(),
            Op::file_write("/etc/hosts", &content_tag(b"x")).unwrap(),
        ];
        for op in ops {
            let request = Request::Op(op);
            let head = request.head();
            let mut lines = head.lines();
            let parsed = Request::parse(lines.next().unwrap(), lines.next().unwrap());
            assert_eq!(parsed, Ok(request));
        }
        for level in [Level::Sus, Level::Sur] {
            for request in [Request::Login(level), Request::Logout(level)] {
                let head = request.head();
                let mut lines = head.lines();
                assert_eq!(
                    Request::parse(lines.next().unwrap(), lines.next().unwrap()),
                    Ok(request)
                );
            }
        }
    }

    #[test]
    fn hostile_requests_are_rejected() {
        let bad = [
            ("XLIN-PRIV 2", "STATUS"),
            ("XLIN-PRIV 1", "OP service-restart a;b"),
            ("XLIN-PRIV 1", "OP service-restart a b"),
            ("XLIN-PRIV 1", "OP user-create root"),
            ("XLIN-PRIV 1", "OP user-create sus-bob"),
            ("XLIN-PRIV 1", "OP system-reboot now"),
            ("XLIN-PRIV 1", "OP system-shutdown now"),
            ("XLIN-PRIV 1", "OP rm-rf /"),
            ("XLIN-PRIV 1", "LOGIN root"),
            ("XLIN-PRIV 1", "LOGIN  sus"),
            ("XLIN-PRIV 1", "status"),
            ("XLIN-PRIV 1", ""),
        ];
        for (protocol, command) in bad {
            assert!(Request::parse(protocol, command).is_err(), "{command:?}");
        }
    }

    #[test]
    fn only_plain_names_of_unprotected_system_files_can_be_edited() {
        for good in [
            "/etc/hosts",
            "/etc/systemd/network/10-a.network",
            "/boot/x",
            "/usr/local/bin/a+b",
        ] {
            assert!(check_system_path(good).is_ok(), "{good}");
        }
        for bad in [
            "hosts",
            "/etc",
            "/etc/",
            "/etc//hosts",
            "//etc/hosts",
            "/etc/./hosts",
            "/etc/../root/x",
            "/etc/a b",
            "/etc/a\n",
            "/usr/bin/xlin",
            "/var/lib/x",
            "/run/xlin/sessions/1000.sur",
            "/etc/passwd",
            "/etc/shadow",
            "/etc/group",
            "/etc/gshadow-",
            "/etc/pam.d/xlin-sur",
        ] {
            assert!(check_system_path(bad).is_err(), "{bad:?}");
        }
        assert!(Op::parse("file-read", Some("/etc/shadow")).is_err());
        assert!(Op::file_write("/etc/passwd", NEW_FILE_TAG).is_err());
        assert!(Op::file_write("/etc/hosts", "zz").is_err());
        assert_eq!(
            Op::FileRead("/etc/hosts".into()).required_level(),
            Level::Sur
        );
        assert_eq!(content_tag(b""), "cbf29ce484222325");
        assert_eq!(content_tag(b"a"), "af63dc4c8601ec8c");
    }

    #[test]
    fn the_level_an_operation_needs_follows_decision_s8() {
        assert_eq!(Op::ServiceRestart("x".into()).required_level(), Level::Sus);
        assert_eq!(Op::LogShow(None).required_level(), Level::Sus);
        assert_eq!(Op::UserCreate("x".into()).required_level(), Level::Sus);
        assert_eq!(Op::UserLock("x".into()).required_level(), Level::Sus);
        assert_eq!(Op::HostnameSet("x".into()).required_level(), Level::Sus);
        assert_eq!(Op::PackageInstall("x".into()).required_level(), Level::Sus);
        assert_eq!(Op::PackageRemove("x".into()).required_level(), Level::Sus);
        assert_eq!(Op::PackageRefresh.required_level(), Level::Sus);
        assert_eq!(Op::PackageUpgrade.required_level(), Level::Sus);
        assert_eq!(Op::UserDelete("x".into()).required_level(), Level::Sur);
        assert_eq!(Op::SystemReboot.required_level(), Level::Sur);
        assert_eq!(Op::SystemShutdown.required_level(), Level::Sur);
    }

    #[test]
    fn responses_round_trip_and_cannot_inject_lines() {
        for r in [
            Response::Ok("a\nb\n".into()),
            Response::Denied("no".into()),
            Response::Error("bad".into()),
        ] {
            assert_eq!(Response::from_wire(&r.to_wire()), r);
        }
        assert_eq!(Response::Denied("a\nOK".into()).to_wire(), "DENIED a OK\n");
        assert_eq!(Response::from_wire("junk").exit_code(), 1);
        assert_eq!(Response::Denied(String::new()).exit_code(), 3);
        assert_eq!(Response::Ok(String::new()).exit_code(), 0);
    }

    #[test]
    fn session_text_round_trips() {
        assert_eq!(parse_session(&session_text(1234)), Some(1234));
        for bad in ["", "expires=", "expires=x", "1234", "expires=-1"] {
            assert_eq!(parse_session(bad), None, "{bad:?}");
        }
    }

    /// A session tree in a temporary directory. The files belong to the user running the tests, who
    /// stands in for root in a non-host `Root`.
    fn tree(uid: u32, level: Level, text: &str, mode: u32) -> (tempdir::Dir, Root) {
        let dir = tempdir::Dir::new();
        let path = dir
            .path()
            .join(session_file(uid, level).trim_start_matches('/'));
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(&path, text).unwrap();
        fs::set_permissions(&path, fs::Permissions::from_mode(mode)).unwrap();
        let root = Root::new(dir.path());
        (dir, root)
    }

    mod tempdir {
        pub struct Dir(std::path::PathBuf);
        impl Dir {
            pub fn new() -> Dir {
                use std::sync::atomic::{AtomicU32, Ordering};
                static N: AtomicU32 = AtomicU32::new(0);
                let p = std::env::temp_dir().join(format!(
                    "xlin-priv-test-{}-{}",
                    std::process::id(),
                    N.fetch_add(1, Ordering::SeqCst)
                ));
                std::fs::create_dir_all(&p).unwrap();
                Dir(p)
            }
            pub fn path(&self) -> &std::path::Path {
                &self.0
            }
        }
        impl Drop for Dir {
            fn drop(&mut self) {
                let _ = std::fs::remove_dir_all(&self.0);
            }
        }
    }

    #[test]
    fn a_live_session_is_seen_and_an_expired_one_is_not() {
        let (_d, root) = tree(1000, Level::Sus, &session_text(2000), 0o644);
        assert_eq!(session_remaining(&root, 1000, Level::Sus, 1500), Some(500));
        assert_eq!(session_remaining(&root, 1000, Level::Sus, 2000), None);
        assert_eq!(session_remaining(&root, 1000, Level::Sus, 2500), None);
        assert_eq!(session_remaining(&root, 1001, Level::Sus, 1500), None);
        assert_eq!(session_remaining(&root, 1000, Level::Sur, 1500), None);
    }

    #[test]
    fn a_session_file_anyone_could_have_written_is_ignored() {
        let (_d, root) = tree(1000, Level::Sus, &session_text(2000), 0o666);
        assert_eq!(session_remaining(&root, 1000, Level::Sus, 1500), None);
        let (_d, root) = tree(1000, Level::Sus, &session_text(2000), 0o664);
        assert_eq!(session_remaining(&root, 1000, Level::Sus, 1500), None);
        let (_d, root) = tree(1000, Level::Sus, "garbage", 0o644);
        assert_eq!(session_remaining(&root, 1000, Level::Sus, 1500), None);
    }

    #[test]
    fn a_symlink_is_not_a_session() {
        let dir = tempdir::Dir::new();
        let target = dir.path().join("real");
        fs::write(&target, session_text(2000)).unwrap();
        let link = dir
            .path()
            .join(session_file(1000, Level::Sus).trim_start_matches('/'));
        fs::create_dir_all(link.parent().unwrap()).unwrap();
        std::os::unix::fs::symlink(&target, &link).unwrap();
        let root = Root::new(dir.path());
        assert_eq!(session_remaining(&root, 1000, Level::Sus, 1500), None);
    }

    #[test]
    fn the_prompt_follows_identity_and_sessions_only() {
        let (_d, root) = tree(1000, Level::Sus, &session_text(2000), 0o644);
        assert_eq!(prompt_level(&root, 1000, 1000, 1500), PromptLevel::Sus);
        assert_eq!(prompt_level(&root, 1000, 1000, 2500), PromptLevel::User);
        assert_eq!(prompt_level(&root, 1001, 1001, 1500), PromptLevel::User);
        assert_eq!(prompt_level(&root, 0, 0, 1500), PromptLevel::Sur);
        assert_eq!(prompt_level(&root, 1001, 0, 1500), PromptLevel::Sur);
        let (_d, root) = tree(1000, Level::Sur, &session_text(2000), 0o644);
        assert_eq!(prompt_level(&root, 1000, 1000, 1500), PromptLevel::Sur);
        assert_eq!(PromptLevel::User.symbol(), "❯");
        assert_eq!(PromptLevel::Sus.symbol(), "◆");
        assert_eq!(PromptLevel::Sur.symbol(), "!");
    }

    #[test]
    fn own_ids_come_from_proc_status() {
        let (real, effective) = own_ids(&Root::host()).unwrap();
        assert_eq!(real, effective);
    }
}
