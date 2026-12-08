// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Colour. Green is success, blue is information and commands, red is errors, everything else is the
//! terminal's own text colour. Meaning never depends on colour alone: every coloured word is also a word.

use crate::args::ColorChoice;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Style {
    pub on: bool,
}

/// Whether to emit colour. An explicit `--color always` or `--color never` wins; `auto` uses colour only
/// on a terminal that is not `TERM=dumb` and when `NO_COLOR` is unset or empty (https://no-color.org).
pub fn color_enabled(
    choice: ColorChoice,
    is_terminal: bool,
    no_color: Option<&str>,
    term: Option<&str>,
) -> bool {
    match choice {
        ColorChoice::Always => true,
        ColorChoice::Never => false,
        ColorChoice::Auto => {
            is_terminal && no_color.is_none_or(str::is_empty) && term != Some("dumb")
        }
    }
}

impl Style {
    pub fn detect(choice: ColorChoice, is_terminal: bool) -> Style {
        let no_color = std::env::var("NO_COLOR").ok();
        let term = std::env::var("TERM").ok();
        Style {
            on: color_enabled(choice, is_terminal, no_color.as_deref(), term.as_deref()),
        }
    }

    fn paint(&self, code: &str, text: &str) -> String {
        if self.on {
            format!("\x1b[{code}m{text}\x1b[0m")
        } else {
            text.to_string()
        }
    }

    pub fn green(&self, text: &str) -> String {
        self.paint("32", text)
    }

    pub fn blue(&self, text: &str) -> String {
        self.paint("34", text)
    }

    pub fn red(&self, text: &str) -> String {
        self.paint("31", text)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn auto_needs_a_terminal() {
        assert!(color_enabled(
            ColorChoice::Auto,
            true,
            None,
            Some("xterm-256color")
        ));
        assert!(!color_enabled(
            ColorChoice::Auto,
            false,
            None,
            Some("xterm")
        ));
    }

    #[test]
    fn no_color_and_dumb_terminals_disable_colour() {
        assert!(!color_enabled(
            ColorChoice::Auto,
            true,
            Some("1"),
            Some("xterm")
        ));
        assert!(
            color_enabled(ColorChoice::Auto, true, Some(""), Some("xterm")),
            "empty NO_COLOR is ignored"
        );
        assert!(!color_enabled(ColorChoice::Auto, true, None, Some("dumb")));
    }

    #[test]
    fn explicit_choice_wins() {
        assert!(color_enabled(
            ColorChoice::Always,
            false,
            Some("1"),
            Some("dumb")
        ));
        assert!(!color_enabled(
            ColorChoice::Never,
            true,
            None,
            Some("xterm")
        ));
    }

    #[test]
    fn painting() {
        let on = Style { on: true };
        let off = Style { on: false };
        assert_eq!(on.green("ok"), "\x1b[32mok\x1b[0m");
        assert_eq!(on.blue("x"), "\x1b[34mx\x1b[0m");
        assert_eq!(on.red("x"), "\x1b[31mx\x1b[0m");
        assert_eq!(off.green("ok"), "ok");
        assert_eq!(off.red("ok"), "ok");
    }
}
