// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The `xlin` command. `main.rs` only calls [`run`]; everything is here so it can be tested.
//!
//! `xlin` reads and presents system state. It does not manage packages (that is `xpm`) and it does
//! not re-implement standard shell commands.

#![forbid(unsafe_code)]

pub mod args;
pub mod files;
pub mod help;
pub mod manual;
pub mod package;
pub mod privileged;
pub mod render;
pub mod style;

use args::{Command, Options, UsageError};
use std::io::{self, IsTerminal, Write};
use style::Style;
use xlin_core::json::{Json, ToJson};
use xlin_core::privilege::{self, Request, Response};
use xlin_core::{doctor, hardware, process, security, service, system, user, Error, Root};

/// Writes to stdout; a closed pipe (`xlin process list | head`) is not an error.
fn emit(text: &str) -> i32 {
    match io::stdout()
        .write_all(text.as_bytes())
        .and_then(|()| io::stdout().flush())
    {
        Ok(()) => 0,
        Err(e) if e.kind() == io::ErrorKind::BrokenPipe => 0,
        Err(e) => {
            eprintln!("xlin: error: cannot write the output: {e}");
            1
        }
    }
}

fn fail(style: &Style, error: &Error) -> i32 {
    eprintln!("xlin: {} {error}", style.red("error:"));
    error.exit_code()
}

/// Prints a report as text, or as JSON when `--json` was given.
fn show(
    opts: &Options,
    human: impl FnOnce() -> String,
    json: impl FnOnce() -> xlin_core::json::Json,
) -> i32 {
    if opts.json {
        emit(&format!("{}\n", json().render()))
    } else {
        emit(&human())
    }
}

/// True when the prompt symbol should be plain ASCII: a terminal that cannot show symbols (`dumb`, or the
/// Linux text console, whose built-in font has no `❯`) or a locale that is not UTF-8. This changes only how the level is drawn, never which level it is.
fn plain_prompt() -> bool {
    let plain_term = std::env::var("TERM").is_ok_and(|t| t == "dumb" || t == "linux");
    let locale = ["LC_ALL", "LC_CTYPE", "LANG"]
        .iter()
        .find_map(|k| std::env::var(k).ok().filter(|v| !v.is_empty()))
        .unwrap_or_default()
        .to_ascii_lowercase();
    plain_term || !(locale.contains("utf-8") || locale.contains("utf8"))
}

/// Prints the helper's answer and returns the exit code: 0 done, 3 not allowed, 1 failed.
fn report(opts: &Options, err_style: &Style, answer: Result<Response, Error>, what: &str) -> i32 {
    match answer {
        Ok(Response::Ok(body)) => {
            let _ = what;
            let text = if body.is_empty() || body.ends_with('\n') {
                body
            } else {
                format!("{body}\n")
            };
            if opts.json {
                let json = Json::obj(vec![
                    ("schema", Json::Uint(xlin_core::JSON_SCHEMA)),
                    ("command", Json::str(what)),
                    ("ok", Json::Bool(true)),
                    ("output", Json::str(&text)),
                ]);
                emit(&format!("{}\n", json.render()))
            } else {
                emit(&text)
            }
        }
        Ok(Response::Denied(why)) => {
            eprintln!("xlin: {} permission denied: {why}", err_style.red("error:"));
            3
        }
        Ok(Response::Error(why)) => {
            eprintln!("xlin: {} {why}", err_style.red("error:"));
            1
        }
        Err(e) => fail(err_style, &e),
    }
}

/// Runs `xlin` with the given arguments (without the program name) and returns the exit code.
pub fn run(args: Vec<String>) -> i32 {
    let (opts, command) = match args::parse(args) {
        Ok(parsed) => parsed,
        Err(e) => {
            let stderr_style = Style::detect(args::ColorChoice::Auto, io::stderr().is_terminal());
            let text = e.text();
            match e {
                UsageError::Message(_) => eprintln!(
                    "xlin: {}",
                    text.replacen("error:", &stderr_style.red("error:"), 1)
                ),
                UsageError::Packages => eprintln!("xlin: {text}"),
            }
            return 2;
        }
    };

    let stdout_tty = io::stdout().is_terminal();
    let style = Style::detect(opts.color, stdout_tty);
    let err_style = Style::detect(opts.color, io::stderr().is_terminal());
    let root = opts.root.clone().map_or_else(Root::host, Root::new);

    match &command {
        Command::Manual => manual::show(stdout_tty),
        Command::Version => emit(&format!("{}\n", help::version_line())),
        Command::Help(None) => emit(&help::general(&style)),
        Command::Help(Some(topic)) if topic == "manual" => manual::show(stdout_tty),
        Command::Help(Some(topic)) => match help::topic(&style, topic) {
            Some(text) => emit(&text),
            None => {
                eprintln!(
                    "xlin: {} no help for '{topic}'. Try: xlin help",
                    err_style.red("error:")
                );
                2
            }
        },
        Command::SystemInfo => {
            let info = system::info(&root);
            show(
                &opts,
                || render::system_info(&style, &info),
                || info.to_json(),
            )
        }
        Command::HardwareInfo => {
            let info = hardware::info(&root);
            show(
                &opts,
                || render::hardware_info(&style, &info),
                || info.to_json(),
            )
        }
        Command::UserInfo(name) => match user::info(&root, name.as_deref()) {
            Ok(info) => show(&opts, || render::user_info(&info), || info.to_json()),
            Err(e) => fail(&err_style, &e),
        },
        Command::ServiceList { failed } => match service::list(&root, *failed) {
            Ok(list) => show(
                &opts,
                || render::service_list(&style, &list),
                || list.to_json(),
            ),
            Err(e) => fail(&err_style, &e),
        },
        Command::ProcessList => match process::list(&root) {
            Ok(list) => show(
                &opts,
                || render::process_list(&style, &list),
                || process::ProcessList(list.clone()).to_json(),
            ),
            Err(e) => fail(&err_style, &e),
        },
        Command::SecurityStatus => {
            let status = security::status(&root);
            show(
                &opts,
                || render::security_status(&style, &status),
                || status.to_json(),
            )
        }
        Command::Prompt => {
            let level = match privilege::own_ids(&root) {
                Some((uid, euid)) => privilege::prompt_level(&root, uid, euid, privilege::now()),
                // If the identity cannot be read, never show more privilege than a normal user has.
                None => privilege::PromptLevel::User,
            };
            let symbol = if plain_prompt() {
                level.ascii()
            } else {
                level.symbol()
            };
            show(
                &opts,
                || format!("{symbol}\n"),
                || {
                    Json::obj(vec![
                        ("schema", Json::Uint(xlin_core::JSON_SCHEMA)),
                        ("command", Json::str("prompt")),
                        ("level", Json::str(level.name())),
                        ("symbol", Json::str(symbol)),
                    ])
                },
            )
        }
        Command::SessionStatus(level) => {
            let left = match privilege::own_ids(&root) {
                Some((uid, _)) => {
                    privilege::session_remaining(&root, uid, *level, privilege::now())
                }
                None => None,
            };
            show(
                &opts,
                || match left {
                    Some(s) => format!(
                        "{} session: active, {} min left\n",
                        level.name().to_uppercase(),
                        s.div_ceil(60)
                    ),
                    None => format!("{} session: inactive\n", level.name().to_uppercase()),
                },
                || {
                    Json::obj(vec![
                        ("schema", Json::Uint(xlin_core::JSON_SCHEMA)),
                        ("command", Json::str(format!("{} status", level.name()))),
                        ("active", Json::Bool(left.is_some())),
                        ("seconds_left", Json::opt_uint(left)),
                    ])
                },
            )
        }
        Command::Login {
            level,
            password_stdin,
        } => {
            if !root.is_host() {
                return fail(
                    &err_style,
                    &Error::Unsupported("logging in cannot be used with --root".to_string()),
                );
            }
            let password = match privileged::read_password(level.name(), *password_stdin) {
                Ok(p) => p,
                Err(e) => return fail(&err_style, &e),
            };
            report(
                &opts,
                &err_style,
                privileged::send(&Request::Login(*level), Some(password)),
                "login",
            )
        }
        Command::Logout(level) => {
            if !root.is_host() {
                return fail(
                    &err_style,
                    &Error::Unsupported("logging out cannot be used with --root".to_string()),
                );
            }
            report(
                &opts,
                &err_style,
                privileged::send(&Request::Logout(*level), None),
                "logout",
            )
        }
        Command::Privileged(op) => {
            if !root.is_host() {
                return fail(
                    &err_style,
                    &Error::Unsupported(
                        "privileged commands cannot be used with --root".to_string(),
                    ),
                );
            }
            report(
                &opts,
                &err_style,
                privileged::send(&Request::Op(op.clone()), None),
                "operation",
            )
        }
        Command::FileEdit(_) | Command::FileReplace(..) if !root.is_host() => fail(
            &err_style,
            &Error::Unsupported("file commands cannot be used with --root".to_string()),
        ),
        Command::FileEdit(path) => report(&opts, &err_style, files::edit(path), "file edit"),
        Command::FileReplace(path, source) => report(
            &opts,
            &err_style,
            files::replace(path, source),
            "file replace",
        ),
        Command::Doctor => {
            let report = doctor::run(&root);
            let code = show(
                &opts,
                || render::doctor_report(&style, &report, opts.quiet),
                || report.to_json(),
            );
            if code == 0 && report.has_errors() {
                1
            } else {
                code
            }
        }
    }
}
