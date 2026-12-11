// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The XlinOS manual shown by `xlin` with no arguments. The text lives in `manual.txt` and is embedded
//! in the program, so it works offline, in a recovery shell and on the first boot.

use std::io::{self, Write};
use std::process::{Command, Stdio};

pub const TEXT: &str = include_str!("manual.txt");

/// Prints the manual. On a terminal it goes through the user's pager (`$PAGER`, else `less`); if no
/// pager can be started, or output is not a terminal, it is printed as plain text.
pub fn show(is_terminal: bool) -> i32 {
    if is_terminal && page(TEXT) {
        return 0;
    }
    match io::stdout()
        .write_all(TEXT.as_bytes())
        .and_then(|()| io::stdout().flush())
    {
        Ok(()) => 0,
        Err(e) if e.kind() == io::ErrorKind::BrokenPipe => 0,
        Err(e) => {
            eprintln!("xlin: error: cannot write the manual: {e}");
            1
        }
    }
}

/// Returns true if a pager ran.
fn page(text: &str) -> bool {
    let configured = std::env::var("PAGER").ok().filter(|p| !p.trim().is_empty());
    let line = configured.unwrap_or_else(|| "less -FX".to_string());
    let mut words = line.split_whitespace();
    let Some(program) = words.next() else {
        return false;
    };
    let Ok(mut child) = Command::new(program)
        .args(words)
        .stdin(Stdio::piped())
        .spawn()
    else {
        return false;
    };
    if let Some(mut stdin) = child.stdin.take() {
        // The reader may quit before the end (pressing q); that is not an error.
        let _ = stdin.write_all(text.as_bytes());
    }
    child.wait().is_ok()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::args::{parse, UsageError};
    use crate::help::COMMANDS;

    fn tokens(line: &str) -> Vec<String> {
        // An example may pipe or redirect the output; only the xlin part is parsed.
        line.split_whitespace()
            .take_while(|w| *w != "|" && *w != ">")
            .map(str::to_string)
            .collect()
    }

    #[test]
    fn layout_is_plain_and_fits_a_small_terminal() {
        assert!(TEXT.ends_with('\n'));
        assert!(!TEXT.contains('\x1b'), "no escape codes");
        assert!(!TEXT.contains('\t'), "no tabs");
        for (n, line) in TEXT.lines().enumerate() {
            assert!(
                line.chars().count() <= 78,
                "line {} is {} columns: {line}",
                n + 1,
                line.chars().count()
            );
        }
    }

    #[test]
    fn has_every_required_section() {
        for heading in [
            "1. WELCOME",
            "2. YOUR PROMPT AND PRIVILEGE LEVELS",
            "3. FIRST STEPS: FILES, FOLDERS AND TEXT",
            "4. THE XLIN COMMANDS",
            "5. INSTALLING AND REMOVING SOFTWARE (XPM)",
            "6. WHEN SOMETHING GOES WRONG",
            "7. GETTING HELP",
        ] {
            assert!(
                TEXT.contains(&format!("\n{heading}\n")),
                "missing section {heading}"
            );
        }
    }

    #[test]
    fn every_example_command_is_a_real_command() {
        let mut checked = 0;
        for line in TEXT.lines() {
            let Some(example) = line.strip_prefix("    $ xlin") else {
                continue;
            };
            let args = tokens(example);
            assert!(
                parse(args.clone()).is_ok(),
                "manual example does not parse: xlin{example}"
            );
            checked += 1;
        }
        assert!(checked >= 10, "expected many examples, found {checked}");
    }

    #[test]
    fn every_quoted_xlin_command_is_a_real_command() {
        let mut checked = 0;
        for (i, part) in TEXT.split('"').enumerate() {
            if i % 2 == 1 && part.starts_with("xlin ") {
                let args = tokens(part).into_iter().skip(1).collect::<Vec<_>>();
                assert!(
                    parse(args).is_ok(),
                    "manual quotes a command that does not exist: \"{part}\""
                );
                checked += 1;
            }
        }
        assert!(checked >= 3, "found only {checked} quoted commands");
    }

    #[test]
    fn manual_and_help_list_the_same_commands() {
        let documented: Vec<&str> = TEXT.lines().filter(|l| l.starts_with("xlin ")).collect();
        let mut expected: Vec<&str> = COMMANDS.iter().map(|c| c.usage).collect();
        let mut documented_sorted = documented.clone();
        documented_sorted.sort_unstable();
        expected.sort_unstable();
        assert_eq!(
            documented_sorted, expected,
            "section 4 headings differ from the command table"
        );
    }

    #[test]
    fn privilege_levels_and_xpm_are_explained_honestly() {
        for symbol in ["❯", "◆", "!"] {
            assert!(TEXT.contains(symbol));
        }
        assert!(TEXT.contains("SUS"));
        assert!(TEXT.contains("SUR"));
        assert!(!TEXT.contains("NOT AVAILABLE IN THIS VERSION"));
        assert!(TEXT.contains("xlin-admin"));
        assert!(TEXT.contains("15 minutes"));
        assert!(TEXT.contains("xpm is not available in this version"));
        assert!(TEXT.contains(&UsageError::Packages.text()));
    }

    #[test]
    fn troubleshooting_covers_the_required_topics() {
        for topic in [
            "Permission denied",
            "No network",
            "A service failed",
            "The disk is full",
            "xlin doctor",
        ] {
            assert!(TEXT.contains(topic), "troubleshooting lacks: {topic}");
        }
    }

    #[test]
    fn the_manual_never_offers_a_package_command_to_xlin() {
        for line in TEXT.lines() {
            for word in ["install", "remove", "upgrade"] {
                assert!(
                    !line.contains(&format!("xlin {word}")),
                    "manual suggests 'xlin {word}': {line}"
                );
            }
        }
    }
}
