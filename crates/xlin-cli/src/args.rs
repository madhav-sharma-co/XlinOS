// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Command-line parsing. Written by hand: the grammar is small and this keeps `xlin` free of dependencies.

use std::path::PathBuf;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ColorChoice {
    Auto,
    Always,
    Never,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Options {
    pub json: bool,
    pub color: ColorChoice,
    /// Read system files from this directory instead of `/` (for tests and for a mounted system).
    pub root: Option<PathBuf>,
    pub quiet: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Command {
    /// `xlin` with no arguments: the complete manual.
    Manual,
    /// `xlin help [TOPIC]`, `xlin --help`, `xlin AREA --help`.
    Help(Option<String>),
    Version,
    SystemInfo,
    HardwareInfo,
    UserInfo(Option<String>),
    ServiceList {
        failed: bool,
    },
    ProcessList,
    SecurityStatus,
    Doctor,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum UsageError {
    /// A problem with how the command was typed.
    Message(String),
    /// A package command was typed. Packages belong to `xpm`.
    Packages,
}

impl UsageError {
    pub fn text(&self) -> String {
        match self {
            UsageError::Message(m) => format!("error: {m}\nTry: xlin help"),
            UsageError::Packages => "Packages are managed by xpm. Try: xpm --help".to_string(),
        }
    }
}

/// Words that would be package commands. `xlin` has none of them.
const PACKAGE_WORDS: [&str; 10] = [
    "install",
    "remove",
    "uninstall",
    "search",
    "update",
    "upgrade",
    "pkg",
    "package",
    "packages",
    "repo",
];

fn message(text: impl Into<String>) -> UsageError {
    UsageError::Message(text.into())
}

fn value_of(
    flag: &str,
    inline: Option<&str>,
    rest: &mut impl Iterator<Item = String>,
) -> Result<String, UsageError> {
    match inline {
        Some(v) => Ok(v.to_string()),
        None => rest
            .next()
            .ok_or_else(|| message(format!("{flag} needs a value"))),
    }
}

pub fn parse(args: impl IntoIterator<Item = String>) -> Result<(Options, Command), UsageError> {
    let mut opts = Options {
        json: false,
        color: ColorChoice::Auto,
        root: None,
        quiet: false,
    };
    let mut words: Vec<String> = Vec::new();
    let (mut want_help, mut want_version, mut failed) = (false, false, false);

    let mut rest = args.into_iter();
    while let Some(arg) = rest.next() {
        let (flag, inline) = match arg.split_once('=') {
            Some((f, v)) if f.starts_with("--") => (f.to_string(), Some(v.to_string())),
            _ => (arg.clone(), None),
        };
        match flag.as_str() {
            "--json" => opts.json = true,
            "--quiet" => opts.quiet = true,
            "--help" | "-h" => want_help = true,
            "--version" => want_version = true,
            "--failed" => failed = true,
            "--color" => {
                opts.color = match value_of("--color", inline.as_deref(), &mut rest)?.as_str() {
                    "auto" => ColorChoice::Auto,
                    "always" => ColorChoice::Always,
                    "never" => ColorChoice::Never,
                    other => {
                        return Err(message(format!(
                            "--color must be auto, always or never, not '{other}'"
                        )))
                    }
                }
            }
            "--root" => {
                opts.root = Some(PathBuf::from(value_of(
                    "--root",
                    inline.as_deref(),
                    &mut rest,
                )?))
            }
            "--" => {
                words.extend(rest.by_ref());
            }
            f if f.starts_with('-') && f.len() > 1 => {
                return Err(message(format!("unknown option '{arg}'")))
            }
            _ => words.push(arg),
        }
    }

    if want_version {
        return Ok((opts, Command::Version));
    }
    if words.is_empty() {
        if want_help {
            return Ok((opts, Command::Help(None)));
        }
        if opts.json {
            return Err(message("the manual has no JSON form; choose a command, for example: xlin system info --json"));
        }
        return Ok((opts, Command::Manual));
    }
    if words[0] == "help" {
        let topic = words[1..].join(" ");
        return Ok((
            opts,
            Command::Help(if topic.is_empty() { None } else { Some(topic) }),
        ));
    }
    if want_help {
        return Ok((opts, Command::Help(Some(words.join(" ")))));
    }
    if PACKAGE_WORDS.contains(&words[0].as_str()) {
        return Err(UsageError::Packages);
    }

    let area = words[0].as_str();
    let verb = words.get(1).map(String::as_str);
    let extra = words.len().saturating_sub(2);
    let no_extra = |cmd: &str| -> Result<(), UsageError> {
        if extra > 0 {
            Err(message(format!(
                "'xlin {cmd}' takes no arguments, but got '{}'",
                words[2..].join(" ")
            )))
        } else {
            Ok(())
        }
    };
    if failed && !(area == "service" && verb == Some("list")) {
        return Err(message("--failed only works with 'xlin service list'"));
    }

    let command = match (area, verb) {
        ("doctor", None) => Command::Doctor,
        ("doctor", Some(_)) => return Err(message("'xlin doctor' takes no arguments")),
        ("system", Some("info")) => {
            no_extra("system info")?;
            Command::SystemInfo
        }
        ("hardware", Some("info")) => {
            no_extra("hardware info")?;
            Command::HardwareInfo
        }
        ("user", Some("info")) => match extra {
            0 => Command::UserInfo(None),
            1 => Command::UserInfo(Some(words[2].clone())),
            _ => return Err(message("'xlin user info' takes at most one account name")),
        },
        ("service", Some("list")) => {
            no_extra("service list")?;
            Command::ServiceList { failed }
        }
        ("process", Some("list")) => {
            no_extra("process list")?;
            Command::ProcessList
        }
        ("security", Some("status")) => {
            no_extra("security status")?;
            Command::SecurityStatus
        }
        ("system" | "hardware" | "user" | "service" | "process" | "security", None) => {
            return Err(message(format!(
                "'xlin {area}' needs a command. Try: xlin help {area}"
            )))
        }
        ("system" | "hardware" | "user" | "service" | "process" | "security", Some(v)) => {
            return Err(message(format!(
                "unknown command 'xlin {area} {v}'. Try: xlin help {area}"
            )))
        }
        _ => return Err(message(format!("unknown command '{area}'"))),
    };
    Ok((opts, command))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn p(line: &str) -> Result<(Options, Command), UsageError> {
        parse(line.split_whitespace().map(str::to_string))
    }

    fn cmd(line: &str) -> Command {
        p(line).unwrap().1
    }

    #[test]
    fn no_arguments_is_the_manual() {
        assert_eq!(cmd(""), Command::Manual);
        assert_eq!(cmd("--color never"), Command::Manual);
    }

    #[test]
    fn manual_has_no_json_form() {
        assert!(matches!(p("--json"), Err(UsageError::Message(_))));
    }

    #[test]
    fn the_preferred_commands() {
        assert_eq!(cmd("system info"), Command::SystemInfo);
        assert_eq!(cmd("hardware info"), Command::HardwareInfo);
        assert_eq!(cmd("user info"), Command::UserInfo(None));
        assert_eq!(
            cmd("user info alice"),
            Command::UserInfo(Some("alice".into()))
        );
        assert_eq!(cmd("service list"), Command::ServiceList { failed: false });
        assert_eq!(
            cmd("service list --failed"),
            Command::ServiceList { failed: true }
        );
        assert_eq!(cmd("process list"), Command::ProcessList);
        assert_eq!(cmd("security status"), Command::SecurityStatus);
        assert_eq!(cmd("doctor"), Command::Doctor);
        assert_eq!(cmd("--version"), Command::Version);
        assert_eq!(cmd("help"), Command::Help(None));
    }

    #[test]
    fn old_names_are_gone() {
        for old in [
            "diagnose",
            "system show",
            "hardware show",
            "user list",
            "service status",
            "version",
            "system kernel",
        ] {
            assert!(p(old).is_err(), "{old} should not be accepted");
        }
    }

    #[test]
    fn options_can_go_anywhere() {
        let (o, c) = p("--json system info").unwrap();
        assert!(o.json);
        assert_eq!(c, Command::SystemInfo);
        let (o, c) = p("system --color=never info --json --root /tmp/x --quiet").unwrap();
        assert_eq!((o.json, o.color, o.quiet), (true, ColorChoice::Never, true));
        assert_eq!(o.root, Some(PathBuf::from("/tmp/x")));
        assert_eq!(c, Command::SystemInfo);
        assert_eq!(
            p("--color always doctor").unwrap().0.color,
            ColorChoice::Always
        );
    }

    #[test]
    fn help_forms() {
        assert_eq!(cmd("--help"), Command::Help(None));
        assert_eq!(cmd("-h"), Command::Help(None));
        assert_eq!(cmd("help manual"), Command::Help(Some("manual".into())));
        assert_eq!(cmd("system --help"), Command::Help(Some("system".into())));
        assert_eq!(
            cmd("help system info"),
            Command::Help(Some("system info".into()))
        );
        assert_eq!(cmd("doctor --help"), Command::Help(Some("doctor".into())));
    }

    #[test]
    fn version_wins() {
        assert_eq!(cmd("system info --version"), Command::Version);
    }

    #[test]
    fn package_commands_do_not_exist() {
        for word in [
            "install",
            "remove",
            "uninstall",
            "search",
            "update",
            "upgrade",
            "pkg",
            "package",
            "packages",
            "repo",
        ] {
            assert_eq!(p(word).unwrap_err(), UsageError::Packages, "{word}");
            assert_eq!(
                p(&format!("{word} firefox")).unwrap_err(),
                UsageError::Packages,
                "{word} firefox"
            );
        }
        assert_eq!(
            UsageError::Packages.text(),
            "Packages are managed by xpm. Try: xpm --help"
        );
    }

    #[test]
    fn usage_errors() {
        for bad in [
            "frobnicate",
            "system",
            "system nope",
            "system info extra",
            "user info a b",
            "doctor now",
            "--nope",
            "--color",
            "--color purple",
            "--root",
            "system info --failed",
            "service list --failed extra",
        ] {
            assert!(
                matches!(p(bad), Err(UsageError::Message(_))),
                "{bad} should be a usage error"
            );
        }
    }

    #[test]
    fn double_dash_ends_options() {
        assert_eq!(
            cmd("user info -- alice"),
            Command::UserInfo(Some("alice".into()))
        );
    }
}
