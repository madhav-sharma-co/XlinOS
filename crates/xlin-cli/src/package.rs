// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The `xpm` command of XlinOS: plain words in front of the package manager.
//!
//! The package manager itself is installed as [`CORE`]. Reading (search, info, list) runs it as the
//! user. Changing the system (install, remove, update, upgrade) is asked of `xlin-privd`, which only
//! does it for an active SUS (or SUR) session and runs the package manager as root. Arguments that start with
//! `-` go to the package manager unchanged, as the user. `xlin` itself still has no package verbs.

use crate::privileged;
use std::io::{self, BufRead, BufReader, IsTerminal, Write};
use std::os::unix::fs::MetadataExt;
use std::os::unix::process::CommandExt;
use std::process::Command;
use xlin_core::privilege::{self, Op};

/// The package manager this command stands in front of.
pub const CORE: &str = "/usr/lib/xpm/xpm";

const HELP: &str = "xpm - the XlinOS package manager

    xpm search WORD       look for a package
    xpm info NAME         show what a package is
    xpm list              show what is installed
    xpm install NAME...   install packages                  (needs SUS)
    xpm remove NAME...    remove packages                   (needs SUS)
    xpm update            fetch the newest package lists    (needs SUS)
    xpm upgrade           upgrade what is installed         (needs SUS)

Start a SUS session with: xlin sus login
Add --yes to skip the question before a change.
Options that start with '-' go to the underlying package manager (xpm -h).
";

/// What the words ask for.
#[derive(Debug, PartialEq, Eq)]
pub enum Action {
    Help,
    /// Run the package manager as the current user with these arguments.
    Core(Vec<String>),
    /// Change the system. `preview` lists what would be affected (empty: nothing to list).
    Change {
        op: Op,
        preview: Vec<String>,
        /// The same change as arguments of the package manager, for a caller that is already root.
        root: Vec<String>,
        yes: bool,
    },
}

fn strings(items: &[&str]) -> Vec<String> {
    items.iter().map(|s| (*s).to_string()).collect()
}

/// Turns the command line into an action. Pure, so it can be tested.
pub fn parse(args: &[String]) -> Result<Action, String> {
    let Some(first) = args.first() else {
        return Ok(Action::Help);
    };
    if matches!(first.as_str(), "help" | "--help") {
        return Ok(Action::Help);
    }
    if first.starts_with('-') {
        return Ok(Action::Core(args.to_vec()));
    }
    let yes = args[1..].iter().any(|a| a == "--yes");
    let names: Vec<String> = args[1..]
        .iter()
        .filter(|a| *a != "--yes")
        .cloned()
        .collect();
    let read = |flag: &str, names: &[String]| {
        Ok(Action::Core(
            [strings(&[flag, "--"]), names.to_vec()].concat(),
        ))
    };
    let none = |verb: &str| {
        if names.is_empty() {
            Ok(())
        } else {
            Err(format!("xpm {verb} takes no name"))
        }
    };
    let some = |verb: &str| {
        if names.is_empty() {
            Err(format!("xpm {verb} needs a name"))
        } else if let Some(bad) = names.iter().find(|n| !privilege::valid_package(n)) {
            Err(format!("'{bad}' is not a valid package name"))
        } else {
            Ok(())
        }
    };
    match first.as_str() {
        "search" => {
            some("search")?;
            read("-Ss", &names)
        }
        "info" => {
            some("info")?;
            read("-Si", &names)
        }
        "list" => {
            none("list")?;
            Ok(Action::Core(strings(&["-Q"])))
        }
        "install" => {
            some("install")?;
            let tail = [strings(&["--"]), names.clone()].concat();
            Ok(Action::Change {
                op: Op::PackageInstall(names.join(",")),
                preview: [
                    strings(&["-Sp", "--needed", "--print-format", "%n %v"]),
                    tail.clone(),
                ]
                .concat(),
                root: [strings(&["-S", "--needed"]), tail].concat(),
                yes,
            })
        }
        "remove" => {
            some("remove")?;
            let tail = [strings(&["--"]), names.clone()].concat();
            Ok(Action::Change {
                op: Op::PackageRemove(names.join(",")),
                preview: [strings(&["-Rsp", "--print-format", "%n %v"]), tail.clone()].concat(),
                root: [strings(&["-Rs"]), tail].concat(),
                yes,
            })
        }
        "update" => {
            none("update")?;
            Ok(Action::Change {
                op: Op::PackageRefresh,
                preview: Vec::new(),
                root: strings(&["-Sy"]),
                yes,
            })
        }
        "upgrade" => {
            none("upgrade")?;
            Ok(Action::Change {
                op: Op::PackageUpgrade,
                preview: strings(&["-Sup", "--print-format", "%n %v"]),
                root: strings(&["-Syu"]),
                yes,
            })
        }
        other => Err(format!("unknown command '{other}'. Try: xpm help")),
    }
}

/// Replaces this process with the package manager.
fn core(args: &[String]) -> i32 {
    let error = Command::new(CORE).args(args).exec();
    eprintln!("xpm: cannot run {CORE}: {error}");
    1
}

fn is_root() -> bool {
    std::fs::metadata("/proc/self").is_ok_and(|m| m.uid() == 0)
}

/// Shows what a change would touch and asks. `Err` carries the exit code to stop with.
fn confirm(preview: &[String], yes: bool) -> Result<(), i32> {
    if preview.is_empty() {
        return Ok(());
    }
    let out = Command::new(CORE).args(preview).output().map_err(|e| {
        eprintln!("xpm: cannot run {CORE}: {e}");
        1
    })?;
    if !out.status.success() {
        let _ = io::stderr().write_all(&out.stderr);
        return Err(1);
    }
    let list = String::from_utf8_lossy(&out.stdout);
    if list.trim().is_empty() {
        println!("Nothing to do.");
        return Err(0);
    }
    println!("This affects:");
    for line in list.lines() {
        println!("  {line}");
    }
    if yes {
        return Ok(());
    }
    if !io::stdin().is_terminal() {
        eprintln!("xpm: no terminal to ask; add --yes");
        return Err(2);
    }
    print!("Continue? [y/N] ");
    let _ = io::stdout().flush();
    let mut answer = String::new();
    let _ = io::stdin().lock().read_line(&mut answer);
    if matches!(answer.trim(), "y" | "Y" | "yes") {
        Ok(())
    } else {
        println!("Nothing was changed.");
        Err(1)
    }
}

/// Asks the helper for the change and prints what it says while it works.
fn ask_helper(op: Op) -> i32 {
    let mut answer = match privileged::start(op) {
        Ok(stream) => BufReader::new(stream),
        Err(e) => {
            eprintln!("xpm: {e}");
            return e.exit_code();
        }
    };
    match relay(&mut answer, &mut io::stdout()) {
        Ok(code) => code,
        Err(why) => {
            eprintln!("xpm: {why}");
            1
        }
    }
}

/// Copies the helper's streamed answer to `out` and returns the exit code it ends with.
pub fn relay(answer: &mut impl BufRead, out: &mut impl Write) -> Result<i32, String> {
    let lost = |e: io::Error| format!("lost contact with the privileged helper: {e}");
    let mut line = Vec::new();
    answer.read_until(b'\n', &mut line).map_err(lost)?;
    let status = String::from_utf8_lossy(&line).trim_end().to_string();
    if status != "OK" {
        if let Some(why) = status.strip_prefix("DENIED ") {
            eprintln!("xpm: {why}");
            return Ok(3);
        }
        return Err(status.strip_prefix("ERROR ").unwrap_or(&status).to_string());
    }
    // The last line is the exit code. Hold such a line back until it is known to be the last one.
    let mut held: Option<Vec<u8>> = None;
    loop {
        line.clear();
        if answer.read_until(b'\n', &mut line).map_err(lost)? == 0 {
            break;
        }
        if let Some(earlier) = held.take() {
            out.write_all(&earlier).map_err(lost)?;
        }
        if line.starts_with(privilege::EXIT_TRAILER.as_bytes()) {
            held = Some(line.clone());
        } else {
            out.write_all(&line)
                .and_then(|()| out.flush())
                .map_err(lost)?;
        }
    }
    held.and_then(|last| {
        String::from_utf8_lossy(&last)
            .strip_prefix(privilege::EXIT_TRAILER)
            .and_then(|code| code.trim().parse().ok())
    })
    .ok_or_else(|| "the privileged helper stopped before the work was finished".to_string())
}

/// Runs the command and returns the exit code.
pub fn run(args: &[String]) -> i32 {
    match parse(args) {
        Err(why) => {
            eprintln!("xpm: {why}");
            2
        }
        Ok(Action::Help) => {
            print!("{HELP}");
            0
        }
        Ok(Action::Core(args)) => core(&args),
        Ok(Action::Change {
            op,
            preview,
            root,
            yes,
        }) => {
            if is_root() {
                return core(&root);
            }
            match confirm(&preview, yes) {
                Ok(()) => ask_helper(op),
                Err(code) => code,
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn words(line: &str) -> Vec<String> {
        line.split_whitespace().map(str::to_string).collect()
    }

    #[test]
    fn reading_runs_the_package_manager_as_the_user() {
        assert_eq!(
            parse(&words("search web")),
            Ok(Action::Core(words("-Ss -- web")))
        );
        assert_eq!(parse(&words("list")), Ok(Action::Core(words("-Q"))));
        assert_eq!(
            parse(&words("-Qkk bash")),
            Ok(Action::Core(words("-Qkk bash")))
        );
    }

    #[test]
    fn changes_go_to_the_helper_with_checked_names() {
        let Ok(Action::Change { op, yes, .. }) = parse(&words("install nano git --yes")) else {
            panic!("install is a change");
        };
        assert_eq!(op, Op::PackageInstall("nano,git".to_string()));
        assert!(yes);
        for bad in [
            "install",
            "install --root=/tmp",
            "install ../x",
            "remove a,b",
            "update now",
            "frobnicate",
        ] {
            assert!(parse(&words(bad)).is_err(), "{bad}");
        }
    }

    #[test]
    fn the_exit_code_is_the_last_line_of_the_answer() {
        let mut out = Vec::new();
        let mut answer = "OK\nworking\nXLIN-EXIT 9\nmore\n\nXLIN-EXIT 1\n".as_bytes();
        assert_eq!(relay(&mut answer, &mut out), Ok(1));
        assert_eq!(out, b"working\nXLIN-EXIT 9\nmore\n\n");
        assert_eq!(
            relay(&mut "DENIED no session\n".as_bytes(), &mut out),
            Ok(3)
        );
        assert!(relay(&mut "OK\nhalf".as_bytes(), &mut out).is_err());
    }
}
