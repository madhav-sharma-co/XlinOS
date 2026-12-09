// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The `xlin` command. `main.rs` only calls [`run`]; everything is here so it can be tested.
//!
//! `xlin` reads and presents system state. It does not manage packages (that is `xpm`) and it does
//! not re-implement standard shell commands.

#![forbid(unsafe_code)]

pub mod args;
pub mod help;
pub mod manual;
pub mod render;
pub mod style;

use args::{Command, Options, UsageError};
use std::io::{self, IsTerminal, Write};
use style::Style;
use xlin_core::json::ToJson;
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
