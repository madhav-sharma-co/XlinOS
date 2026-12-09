// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! A small JSON value and writer. Output only: `xlin` never parses JSON.

use std::fmt::Write as _;

#[derive(Debug, Clone, PartialEq)]
pub enum Json {
    Null,
    Bool(bool),
    Uint(u64),
    Str(String),
    Arr(Vec<Json>),
    Obj(Vec<(String, Json)>),
}

/// Implemented by every report type.
pub trait ToJson {
    fn to_json(&self) -> Json;
}

impl Json {
    pub fn obj(fields: Vec<(&str, Json)>) -> Json {
        Json::Obj(
            fields
                .into_iter()
                .map(|(k, v)| (k.to_string(), v))
                .collect(),
        )
    }

    pub fn str(text: impl Into<String>) -> Json {
        Json::Str(text.into())
    }

    pub fn opt_str(value: &Option<String>) -> Json {
        value.as_ref().map_or(Json::Null, |s| Json::Str(s.clone()))
    }

    pub fn opt_uint(value: Option<u64>) -> Json {
        value.map_or(Json::Null, Json::Uint)
    }

    pub fn opt_bool(value: Option<bool>) -> Json {
        value.map_or(Json::Null, Json::Bool)
    }

    /// Pretty-printed with two-space indentation, no trailing newline.
    pub fn render(&self) -> String {
        let mut out = String::new();
        write_value(self, &mut out, 0);
        out
    }
}

fn indent(out: &mut String, depth: usize) {
    for _ in 0..depth {
        out.push_str("  ");
    }
}

fn write_value(value: &Json, out: &mut String, depth: usize) {
    match value {
        Json::Null => out.push_str("null"),
        Json::Bool(b) => out.push_str(if *b { "true" } else { "false" }),
        Json::Uint(n) => {
            let _ = write!(out, "{n}");
        }
        Json::Str(s) => write_string(s, out),
        Json::Arr(items) if items.is_empty() => out.push_str("[]"),
        Json::Arr(items) => {
            out.push_str("[\n");
            for (i, item) in items.iter().enumerate() {
                indent(out, depth + 1);
                write_value(item, out, depth + 1);
                out.push_str(if i + 1 < items.len() { ",\n" } else { "\n" });
            }
            indent(out, depth);
            out.push(']');
        }
        Json::Obj(fields) if fields.is_empty() => out.push_str("{}"),
        Json::Obj(fields) => {
            out.push_str("{\n");
            for (i, (key, item)) in fields.iter().enumerate() {
                indent(out, depth + 1);
                write_string(key, out);
                out.push_str(": ");
                write_value(item, out, depth + 1);
                out.push_str(if i + 1 < fields.len() { ",\n" } else { "\n" });
            }
            indent(out, depth);
            out.push('}');
        }
    }
}

fn write_string(text: &str, out: &mut String) {
    out.push('"');
    for c in text.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => {
                let _ = write!(out, "\\u{:04x}", c as u32);
            }
            c => out.push(c),
        }
    }
    out.push('"');
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn scalars_and_escaping() {
        assert_eq!(Json::Null.render(), "null");
        assert_eq!(Json::Bool(true).render(), "true");
        assert_eq!(Json::Uint(42).render(), "42");
        assert_eq!(
            Json::str("a\"b\\c\nd\te\u{1}").render(),
            "\"a\\\"b\\\\c\\nd\\te\\u0001\""
        );
        assert_eq!(Json::str("naïve ✓").render(), "\"naïve ✓\"");
    }

    #[test]
    fn nested_layout() {
        let doc = Json::obj(vec![
            ("a", Json::Arr(vec![Json::Uint(1), Json::Uint(2)])),
            ("b", Json::Arr(vec![])),
            ("c", Json::obj(vec![])),
            ("d", Json::obj(vec![("e", Json::Null)])),
        ]);
        let expected = "{\n  \"a\": [\n    1,\n    2\n  ],\n  \"b\": [],\n  \"c\": {},\n  \"d\": {\n    \"e\": null\n  }\n}";
        assert_eq!(doc.render(), expected);
    }

    #[test]
    fn optional_helpers() {
        assert_eq!(Json::opt_str(&None), Json::Null);
        assert_eq!(Json::opt_str(&Some("x".into())), Json::Str("x".into()));
        assert_eq!(Json::opt_uint(Some(3)), Json::Uint(3));
        assert_eq!(Json::opt_bool(None), Json::Null);
    }
}
