use super::Finding;
use std::fs;
use std::path::{Path, PathBuf};

const MAX_FILE_BYTES: u64 = 1024 * 1024;
const WHY_LEGACY: &str = "helper tools here are written in rust, not shell/c/awk/jq";
const WHY_COMMENT: &str = "no comments in code, put context in names, descriptions or commits";
const WHY_SUPPRESS: &str = "fix the warning instead of silencing it with allow or expect";
const WHY_MARKER: &str = concat!(
    "no leftover ",
    "to",
    "do/fix",
    "me/x",
    "xx/ha",
    "ck markers in code"
);
const WHY_WHITESPACE: &str = "strip trailing whitespace and use LF line endings";
const WHY_NEWLINE: &str = "end text files with a single newline";
const WHY_LARGE: &str = "keep large files out of git history";

fn is_forbidden_ext(ext: &str) -> bool {
    matches!(ext, "sh" | "c" | "awk" | "jq")
}

fn is_image_ext(ext: &str) -> bool {
    matches!(ext, "png" | "jpg" | "jpeg" | "webp" | "svg" | "ico")
}

fn strip_strings(line: &str) -> String {
    let bytes = line.as_bytes();
    let mut out = String::with_capacity(line.len());
    let mut i = 0usize;
    let mut in_double = false;
    let mut in_single = false;

    while i < bytes.len() {
        let b = bytes[i];
        if in_double {
            if b == b'\\' && i + 1 < bytes.len() {
                i += 2;
                continue;
            }
            if b == b'"' {
                in_double = false;
            }
            out.push('x');
            i += 1;
            continue;
        }
        if in_single {
            if b == b'\\' && i + 1 < bytes.len() {
                i += 2;
                continue;
            }
            if b == b'\'' {
                in_single = false;
            }
            out.push('x');
            i += 1;
            continue;
        }
        if b == b'"' {
            in_double = true;
            out.push('x');
            i += 1;
            continue;
        }
        if b == b'\'' && !(i + 1 < bytes.len() && bytes[i + 1] == b'\'') {
            let is_char_lit = (i + 2 < bytes.len() && bytes[i + 2] == b'\'')
                || (i + 3 < bytes.len() && bytes[i + 1] == b'\\' && bytes[i + 3] == b'\'');
            if is_char_lit {
                in_single = true;
                out.push('x');
                i += 1;
                continue;
            }
        }
        let ch = line[i..].chars().next().unwrap_or(' ');
        out.push(ch);
        i += ch.len_utf8();
    }
    out
}

fn after_space(line: &str, marker: &str) -> Option<usize> {
    let mut from = 0usize;
    while let Some(pos) = line[from..].find(marker) {
        let at = from + pos;
        if at == 0 || line[..at].ends_with([' ', '\t']) {
            return Some(at);
        }
        from = at + marker.len();
    }
    None
}

fn comment_in_line(ext: &str, line: &str, in_nix_multiline: bool) -> bool {
    let trimmed = line.trim_start();
    match ext {
        "nix" | "toml" | "yml" | "yaml" => {
            if trimmed.starts_with('#') {
                return true;
            }
            if in_nix_multiline {
                return false;
            }
            let stripped = strip_strings(line);
            after_space(&stripped, "#").is_some()
        }
        "lua" => {
            if trimmed.starts_with("--") {
                return true;
            }
            let stripped = strip_strings(line);
            after_space(&stripped, "--").is_some()
        }
        "kdl" | "rs" | "mjs" => {
            if trimmed.starts_with("//") || trimmed.starts_with("/*") {
                return true;
            }
            let stripped = strip_strings(line);
            after_space(&stripped, "//").is_some() || after_space(&stripped, "/*").is_some()
        }
        "css" => strip_strings(line).contains("/*"),
        _ => false,
    }
}

fn has_suppression(line: &str) -> bool {
    const PATTERNS: [&str; 4] = [
        concat!("#[", "allow("),
        concat!("#![", "allow("),
        concat!("#[", "expect("),
        concat!("#![", "expect("),
    ];
    PATTERNS.iter().any(|p| line.contains(p))
}

fn find_marker(line: &str) -> Option<&'static str> {
    const MARKERS: [&str; 4] = [
        concat!("TO", "DO"),
        concat!("FIX", "ME"),
        concat!("X", "XX"),
        concat!("HA", "CK"),
    ];
    for marker in MARKERS {
        let mut from = 0usize;
        while let Some(pos) = line[from..].find(marker) {
            let at = from + pos;
            let before_ok = line[..at]
                .chars()
                .next_back()
                .is_none_or(|c| !c.is_ascii_alphanumeric() && c != '_');
            let after_ok = line[at + marker.len()..]
                .chars()
                .next()
                .is_none_or(|c| !c.is_ascii_alphanumeric() && c != '_');
            if before_ok && after_ok {
                return Some(marker);
            }
            from = at + marker.len();
        }
    }
    None
}

fn check_file_content(path_label: &str, ext: &str, raw: &str, findings: &mut Vec<Finding>) {
    let is_code = matches!(
        ext,
        "nix" | "lua" | "kdl" | "rs" | "mjs" | "css" | "toml" | "yml" | "yaml"
    );
    let is_text = is_code || matches!(ext, "md" | "json" | "html" | "txt");

    if !is_text {
        return;
    }

    if raw.contains('\r') {
        findings.push(Finding {
            rule: "whitespace",
            at: path_label.to_owned(),
            found: "CRLF line endings".to_owned(),
            expected: "LF line endings only".to_owned(),
            why: WHY_WHITESPACE,
            fix: "Convert the file to LF line endings.".to_owned(),
        });
    }

    if !raw.is_empty() && (!raw.ends_with('\n') || raw.ends_with("\n\n")) {
        findings.push(Finding {
            rule: "final-newline",
            at: path_label.to_owned(),
            found: if raw.ends_with('\n') {
                "multiple trailing newlines".to_owned()
            } else {
                "missing trailing newline".to_owned()
            },
            expected: "exactly one trailing newline".to_owned(),
            why: WHY_NEWLINE,
            fix: "End the file with a single LF newline.".to_owned(),
        });
    }

    let mut in_nix_multiline = false;
    for (idx, line) in raw.lines().enumerate() {
        let line_no = idx + 1;
        let loc = format!("{path_label}:{line_no}");

        if line.ends_with([' ', '\t']) {
            findings.push(Finding {
                rule: "whitespace",
                at: loc.clone(),
                found: "trailing whitespace".to_owned(),
                expected: "no trailing spaces or tabs".to_owned(),
                why: WHY_WHITESPACE,
                fix: "Trim trailing whitespace on this line.".to_owned(),
            });
        }

        if is_code && comment_in_line(ext, line, in_nix_multiline) {
            findings.push(Finding {
                rule: "comment",
                at: loc.clone(),
                found: line.trim().to_owned(),
                expected: "no comments in code".to_owned(),
                why: WHY_COMMENT,
                fix: "Remove the comment and encode intent in names or descriptions.".to_owned(),
            });
        }

        if ext == "nix" {
            let stripped = strip_strings(line);
            let count = stripped.matches("''").count();
            if count % 2 == 1 {
                in_nix_multiline = !in_nix_multiline;
            }
        }

        if ext == "rs" && has_suppression(line) {
            findings.push(Finding {
                rule: "lint-suppression",
                at: loc.clone(),
                found: line.trim().to_owned(),
                expected: "no allow or expect lint attributes".to_owned(),
                why: WHY_SUPPRESS,
                fix: "Restructure the code so no lint fires.".to_owned(),
            });
        }

        if is_code && let Some(marker) = find_marker(line) {
            findings.push(Finding {
                rule: "marker",
                at: loc,
                found: marker.to_owned(),
                expected: "no work markers in code".to_owned(),
                why: WHY_MARKER,
                fix: "Finish the work or remove the marker.".to_owned(),
            });
        }
    }
}

pub(super) fn walk_sources(
    root: &Path,
    dir: &Path,
    count: &mut usize,
    findings: &mut Vec<Finding>,
) {
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    let mut paths: Vec<PathBuf> = entries.filter_map(|e| e.ok().map(|x| x.path())).collect();
    paths.sort();

    for path in paths {
        let Some(name) = path.file_name().and_then(|s| s.to_str()) else {
            continue;
        };
        if matches!(
            name,
            ".git" | ".agents" | ".claude" | ".codex" | ".gemini" | "result" | "target"
        ) {
            continue;
        }
        let Ok(meta) = fs::symlink_metadata(&path) else {
            continue;
        };
        if meta.file_type().is_symlink() {
            continue;
        }
        if meta.is_dir() {
            walk_sources(root, &path, count, findings);
            continue;
        }
        if matches!(name, "flake.lock" | "LICENSE" | "AGENTS.md") {
            continue;
        }

        *count += 1;
        let rel = path
            .strip_prefix(root)
            .unwrap_or(&path)
            .display()
            .to_string();
        let ext = path.extension().and_then(|s| s.to_str()).unwrap_or("");

        if is_forbidden_ext(ext) {
            findings.push(Finding {
                rule: "legacy-file",
                at: rel,
                found: format!(".{ext} file"),
                expected: "Rust (.rs) or Nix (.nix) source".to_owned(),
                why: WHY_LEGACY,
                fix: "Rewrite the helper in Rust and delete the legacy file.".to_owned(),
            });
            continue;
        }

        if meta.len() > MAX_FILE_BYTES && !is_image_ext(ext) {
            findings.push(Finding {
                rule: "large-file",
                at: rel,
                found: format!("{} bytes", meta.len()),
                expected: format!("at most {MAX_FILE_BYTES} bytes"),
                why: WHY_LARGE,
                fix: "Keep large generated or binary data outside the repository.".to_owned(),
            });
            continue;
        }

        if let Ok(raw) = fs::read_to_string(&path) {
            check_file_content(&rel, ext, &raw, findings);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detects_line_and_inline_comments_without_tripping_strings() {
        assert!(comment_in_line("nix", "  # comment", false));
        assert!(comment_in_line("nix", "foo = 1; # inline", false));
        assert!(!comment_in_line("nix", "color = \"#1F1F28\";", false));
        assert!(!comment_in_line(
            "nix",
            "flake = \".#arda-nirvana\";",
            false
        ));
        assert!(!comment_in_line("nix", "written as #rrggbb", true));
        assert!(comment_in_line("rs", "let x = 1; // inline", false));
        assert!(!comment_in_line(
            "rs",
            "let url = \"https://example.com\";",
            false
        ));
        assert!(!comment_in_line("rs", "#![forbid(unsafe_code)]", false));
        assert!(comment_in_line("lua", "local x = 1 -- inline", false));
        assert!(comment_in_line("css", "body { /* bad */ }", false));
    }

    #[test]
    fn detects_suppressions_markers_and_forbidden_extensions() {
        let mut findings = Vec::new();
        let bad = concat!(
            "#[",
            "allow(dead_code)]\n",
            "fn f() { let x = \"",
            "TO",
            "DO\"; }\n"
        );
        check_file_content("sample.rs", "rs", bad, &mut findings);
        let rules: Vec<&str> = findings.iter().map(|f| f.rule).collect();
        assert!(rules.contains(&"lint-suppression"));
        assert!(rules.contains(&"marker"));
        assert!(is_forbidden_ext("sh"));
        assert!(is_forbidden_ext("jq"));
        assert!(!is_forbidden_ext("rs"));
    }
}
