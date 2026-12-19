#![forbid(unsafe_code)]

use nixos_json::{Json, parse as parse_json};
use std::collections::HashSet;
use std::env;
use std::fs;
use std::io::{self, Read};
use std::os::unix::fs::symlink;
use std::path::{Path, PathBuf};
use std::process::{Command, ExitCode};
use std::time::{Instant, SystemTime, UNIX_EPOCH};

const GIT_BIN: &str = match option_env!("GIT_BIN") {
    Some(v) => v,
    None => "git",
};
const RUSTFMT_BIN: &str = match option_env!("RUSTFMT_BIN") {
    Some(v) => v,
    None => "rustfmt",
};
const CLIPPY_BIN: &str = match option_env!("CLIPPY_BIN") {
    Some(v) => v,
    None => "clippy-driver",
};

const MAX_FILE_BYTES: u64 = 1024 * 1024;
const MAX_SUBJECT: usize = 72;
const ZERO_SHA: &str = "0000000000000000000000000000000000000000";

const WHY_LEGACY: &str = "This repository builds helper tools in Rust. Shell, C, awk and jq files are not kept in the tree.";
const WHY_COMMENT: &str = "Code files carry no comments. Put intent into names, option descriptions, error messages or commit subjects.";
const WHY_SUPPRESS: &str =
    "Lints are never silenced. Restructure the code until the compiler and clippy pass cleanly.";
const WHY_MARKER: &str = concat!(
    "TO",
    "DO, FIX",
    "ME, X",
    "XX and HA",
    "CK markers leave unowned work in the tree."
);
const WHY_WHITESPACE: &str = "Trailing whitespace and CRLF line endings create noisy diffs.";
const WHY_NEWLINE: &str =
    "Every non-empty text file ends with one newline so appending lines keeps diffs minimal.";
const WHY_LARGE: &str = "Large files bloat git history forever.";
const WHY_FORMAT: &str =
    "Every subject uses <scope>: <summary> so history can be scanned without opening diffs.";
const WHY_SCOPE: &str = "Scopes must name a real part of the tree with valid brace syntax.";
const WHY_CASE: &str =
    "Commit subjects are entirely lowercase so git log reads as one uniform list.";
const WHY_WORDS: &str = "Commit subjects avoid filler words and keep wording plain.";
const WHY_PUNCT: &str =
    "Commit subjects are a single plain phrase with no trailing period, semicolon or em dash.";
const WHY_LENGTH: &str = "Subjects over 72 characters wrap in git log and terminals.";
const WHY_SPACING: &str = "Double or trailing spaces in subjects break clean log formatting.";
const WHY_BODY: &str =
    "Commits carry a subject line only; reasons belong in option descriptions or bindings.";
const WHY_WIP: &str = "Work-in-progress, fixup and squash commits belong folded before pushing.";
const WHY_MERGE: &str = "History stays linear so bisecting and rollback stay exact.";
const WHY_SIGNED: &str =
    "Every commit is GPG signed because signed-upgrade verifies the author's key.";
const WHY_EMPTY: &str = "Empty commits add noise without changing the system.";
const WHY_INVENTORY: &str = "Every Rust source file must be listed in nix/flake/checks.nix so clippy checks the whole tree.";

struct Finding {
    rule: &'static str,
    at: String,
    found: String,
    expected: String,
    why: &'static str,
    fix: String,
}

impl Finding {
    fn emit(&self) {
        eprintln!("error[{}] {}", self.rule, self.at);
        eprintln!("  found    {}", self.found);
        eprintln!("  expected {}", self.expected);
        eprintln!("  why      {}", self.why);
        eprintln!("  fix      {}", self.fix);
    }
}

fn emit_outcome(tool: &str, checked: &str, findings: &[Finding], started: Instant) -> ExitCode {
    let secs = started.elapsed().as_secs_f64();
    if findings.is_empty() {
        println!("{tool}: ok, {checked} in {secs:.2} s");
        ExitCode::SUCCESS
    } else {
        for f in findings {
            f.emit();
        }
        eprintln!(
            "{tool}: {} finding(s) in {checked} in {secs:.2} s",
            findings.len()
        );
        ExitCode::FAILURE
    }
}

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

fn walk_sources(root: &Path, dir: &Path, count: &mut usize, findings: &mut Vec<Finding>) {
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

fn clean_commit_message(message: &str) -> String {
    let mut lines: Vec<&str> = Vec::new();
    for line in message.lines() {
        if line.starts_with("# ------------------------ >8") {
            break;
        }
        if !line.starts_with('#') {
            lines.push(line);
        }
    }
    while lines.last().is_some_and(|l| l.trim().is_empty()) {
        lines.pop();
    }
    lines.join("\n")
}

fn expand_scope(scope: &str) -> Option<Vec<String>> {
    if scope.is_empty() {
        return None;
    }
    if let Some(open) = scope.find('{') {
        let close = scope.find('}')?;
        if close <= open + 1 || close + 1 != scope.len() {
            return None;
        }
        let prefix = &scope[..open];
        let inner = &scope[open + 1..close];
        let mut out = Vec::new();
        for part in inner.split(',') {
            if part.is_empty() || part.contains(['{', '}']) {
                return None;
            }
            out.push(format!("{prefix}{part}"));
        }
        Some(out)
    } else if scope.contains('}') {
        None
    } else {
        Some(vec![scope.to_owned()])
    }
}

fn valid_scope_item(item: &str) -> bool {
    if item.is_empty()
        || !item.bytes().all(|b| {
            b.is_ascii_lowercase() || b.is_ascii_digit() || matches!(b, b'-' | b'_' | b'/')
        })
    {
        return false;
    }
    let head = item.split('/').next().unwrap_or("");
    matches!(
        head,
        "flake"
            | "treewide"
            | "meta"
            | "docs"
            | "readme"
            | "gitignore"
            | "nix"
            | "rust"
            | "parts"
            | "hosts"
            | "modules"
            | "core"
            | "desktop"
            | "hardware"
            | "options"
            | "profiles"
            | "services"
            | "homes"
            | "waybar"
            | "niri"
            | "neovim"
            | "firefox"
            | "ghostty"
            | "starship"
            | "git"
            | "gpg"
            | "obs"
            | "t3code"
            | "wallpapers"
    )
}

fn has_word(text: &str, word: &str) -> bool {
    text.split(|c: char| !c.is_ascii_alphanumeric() && c != '-' && c != '_')
        .any(|tok| tok == word)
}

fn check_commit_message(place: &str, raw: &str) -> Vec<Finding> {
    let mut findings = Vec::new();
    let cleaned = clean_commit_message(raw);
    let mut lines = cleaned.lines();
    let subject = lines.next().unwrap_or("");
    let at = format!("{place} \"{subject}\"");

    if subject.is_empty() {
        findings.push(Finding {
            rule: "subject-format",
            at,
            found: "empty commit message".to_owned(),
            expected: "<scope>: <summary>".to_owned(),
            why: WHY_FORMAT,
            fix: "Write a lowercase <scope>: <summary> subject.".to_owned(),
        });
        return findings;
    }

    if subject.starts_with("fixup!")
        || subject.starts_with("squash!")
        || subject.starts_with("amend!")
        || has_word(subject, "wip")
    {
        findings.push(Finding {
            rule: "work-in-progress",
            at,
            found: subject.to_owned(),
            expected: "a finished commit subject".to_owned(),
            why: WHY_WIP,
            fix: "Squash or reword the commit before pushing.".to_owned(),
        });
        return findings;
    }

    if subject.chars().any(char::is_uppercase) {
        findings.push(Finding {
            rule: "summary-case",
            at: at.clone(),
            found: subject.to_owned(),
            expected: subject.to_lowercase(),
            why: WHY_CASE,
            fix: "Rewrite the subject in lowercase.".to_owned(),
        });
    }

    if subject.chars().count() > MAX_SUBJECT {
        findings.push(Finding {
            rule: "subject-length",
            at: at.clone(),
            found: format!("{} characters", subject.chars().count()),
            expected: format!("at most {MAX_SUBJECT} characters"),
            why: WHY_LENGTH,
            fix: "Shorten the subject without adding a body.".to_owned(),
        });
    }

    if subject.contains("  ") || subject.starts_with(' ') || subject.ends_with(' ') {
        findings.push(Finding {
            rule: "subject-spacing",
            at: at.clone(),
            found: subject.to_owned(),
            expected: "single spaces and none at the ends".to_owned(),
            why: WHY_SPACING,
            fix: "Remove the extra spaces.".to_owned(),
        });
    }

    if let Some((scope, summary)) = subject.split_once(": ") {
        match expand_scope(scope) {
            Some(items) if items.iter().all(|s| valid_scope_item(s)) => {}
            _ => findings.push(Finding {
                rule: "scope-syntax",
                at: at.clone(),
                found: scope.to_owned(),
                expected:
                    "a known lowercase scope such as services/pihole, nix/checks or rust/stella"
                        .to_owned(),
                why: WHY_SCOPE,
                fix: "Use a valid scope naming the area touched.".to_owned(),
            }),
        }

        if summary.is_empty() {
            findings.push(Finding {
                rule: "subject-format",
                at: at.clone(),
                found: subject.to_owned(),
                expected: "<scope>: <summary>".to_owned(),
                why: WHY_FORMAT,
                fix: "Add a short lowercase summary after the colon.".to_owned(),
            });
        }

        if summary.ends_with('.') || summary.contains(';') || summary.contains('—') {
            findings.push(Finding {
                rule: "summary-punctuation",
                at: at.clone(),
                found: summary.to_owned(),
                expected: "no trailing period, semicolon or em dash".to_owned(),
                why: WHY_PUNCT,
                fix: "Remove the punctuation or split into two commits.".to_owned(),
            });
        }

        if has_word(summary, "the") || has_word(summary, "drop") || summary.contains("safe rust") {
            findings.push(Finding {
                rule: "summary-words",
                at: at.clone(),
                found: summary.to_owned(),
                expected: "plain wording without 'the', 'drop' or 'safe rust'".to_owned(),
                why: WHY_WORDS,
                fix:
                    "Use 'remove' instead of 'drop', 'rust' instead of 'safe rust', and omit 'the'."
                        .to_owned(),
            });
        }
    } else {
        findings.push(Finding {
            rule: "subject-format",
            at: at.clone(),
            found: subject.to_owned(),
            expected: "<scope>: <summary>".to_owned(),
            why: WHY_FORMAT,
            fix: "Prefix the summary with '<scope>: '.".to_owned(),
        });
    }

    if let Some(extra) = lines.find(|l| !l.trim().is_empty()) {
        findings.push(Finding {
            rule: "body",
            at,
            found: extra.trim().to_owned(),
            expected: "subject line only".to_owned(),
            why: WHY_BODY,
            fix: "Remove the commit body.".to_owned(),
        });
    }

    findings
}

fn git_output(args: &[&str]) -> Result<String, String> {
    let out = Command::new(GIT_BIN)
        .args(args)
        .output()
        .map_err(|e| format!("git failed: {e}"))?;
    if !out.status.success() {
        return Err(format!("git {} exited with {}", args.join(" "), out.status));
    }
    String::from_utf8(out.stdout).map_err(|e| format!("invalid utf-8 from git: {e}"))
}

fn check_commit_range(range: &str, findings: &mut Vec<Finding>) -> Result<usize, String> {
    let list = git_output(&["rev-list", "--reverse", range])?;
    let shas: Vec<&str> = list.lines().filter(|l| !l.is_empty()).collect();

    for sha in &shas {
        let short = &sha[..sha.len().min(10)];
        let meta = git_output(&["show", "-s", "--format=%G?%x1f%P%x1f%B", sha])?;
        let mut parts = meta.splitn(3, '\x1f');
        let sig = parts.next().unwrap_or("N").trim();
        let parents: Vec<&str> = parts
            .next()
            .unwrap_or("")
            .split_whitespace()
            .filter(|p| !p.is_empty())
            .collect();
        let message = parts.next().unwrap_or("");
        let place = format!("commit {short}");

        findings.extend(check_commit_message(&place, message));

        if parents.len() > 1 {
            findings.push(Finding {
                rule: "merge-commit",
                at: place.clone(),
                found: format!("{} parents", parents.len()),
                expected: "a linear commit with one parent".to_owned(),
                why: WHY_MERGE,
                fix: "Rebase instead of merging.".to_owned(),
            });
        }

        if !matches!(sig, "G" | "U") {
            findings.push(Finding {
                rule: if sig == "B" {
                    "bad-signature"
                } else {
                    "unsigned"
                },
                at: place.clone(),
                found: format!("git signature status {sig}"),
                expected: "a valid GPG signature (G or U)".to_owned(),
                why: WHY_SIGNED,
                fix: "Sign the commit with GPG before pushing.".to_owned(),
            });
        }

        let files = git_output(&["diff-tree", "--no-commit-id", "--name-only", "-r", sha])?;
        if files.trim().is_empty() {
            findings.push(Finding {
                rule: "empty-commit",
                at: place,
                found: "0 files changed".to_owned(),
                expected: "at least one changed file".to_owned(),
                why: WHY_EMPTY,
                fix: "Remove the empty commit.".to_owned(),
            });
        }
    }

    Ok(shas.len())
}

fn run_pre_push(remote: &str, started: Instant) -> ExitCode {
    let mut stdin_buf = String::new();
    if let Err(err) = io::stdin().read_to_string(&mut stdin_buf) {
        eprintln!("nixos-lint: failed to read stdin: {err}");
        return ExitCode::from(2);
    }

    let default_base = git_output(&["rev-parse", "-q", "--verify", &format!("{remote}/main")])
        .ok()
        .map(|s| s.trim().to_owned())
        .unwrap_or_default();

    let mut findings = Vec::new();
    let mut total_commits = 0usize;

    for line in stdin_buf.lines() {
        let mut fields = line.split_whitespace();
        let Some(_local_ref) = fields.next() else {
            continue;
        };
        let Some(local_sha) = fields.next() else {
            continue;
        };
        let Some(remote_ref) = fields.next() else {
            continue;
        };
        let Some(remote_sha) = fields.next() else {
            continue;
        };

        if local_sha == ZERO_SHA {
            continue;
        }

        let base = if remote_sha == ZERO_SHA {
            default_base.clone()
        } else {
            if remote_ref == "refs/heads/main" {
                let ff = Command::new(GIT_BIN)
                    .args(["merge-base", "--is-ancestor", remote_sha, local_sha])
                    .status()
                    .is_ok_and(|s| s.success());
                if !ff {
                    findings.push(Finding {
                        rule: "non-fast-forward",
                        at: format!("push of {} to main", &local_sha[..local_sha.len().min(10)]),
                        found: format!("{remote_sha} is not an ancestor of {local_sha}"),
                        expected: "a fast-forward push keeping main linear".to_owned(),
                        why: WHY_MERGE,
                        fix: "Run git pull --rebase origin main and push again.".to_owned(),
                    });
                    continue;
                }
            }
            remote_sha.to_owned()
        };

        let range = if base.is_empty() {
            local_sha.to_owned()
        } else {
            format!("{base}..{local_sha}")
        };

        match check_commit_range(&range, &mut findings) {
            Ok(n) => total_commits += n,
            Err(err) => {
                eprintln!("nixos-lint: {err}");
                return ExitCode::from(2);
            }
        }
    }

    emit_outcome(
        "pre-push",
        &format!("{total_commits} commit(s) to {remote}"),
        &findings,
        started,
    )
}

fn run_outdated(dir: &Path, grace_days: i64, started: Instant) -> ExitCode {
    let lock_path = dir.join("flake.lock");
    let raw = match fs::read(&lock_path) {
        Ok(bytes) => bytes,
        Err(err) => {
            eprintln!("nixos-lint: failed to read {}: {err}", lock_path.display());
            return ExitCode::from(2);
        }
    };
    let Some(root) = parse_json(&raw) else {
        eprintln!("nixos-lint: invalid JSON in {}", lock_path.display());
        return ExitCode::from(2);
    };
    let Some(nodes) = root.get("nodes").and_then(Json::as_object) else {
        eprintln!("nixos-lint: missing nodes in {}", lock_path.display());
        return ExitCode::from(2);
    };

    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_secs())
        .cast_signed();

    let mut findings = Vec::new();
    let mut checked = 0usize;

    for (name, node) in nodes {
        if name == "root" {
            continue;
        }
        let Some(last_mod) = node
            .get("locked")
            .and_then(|l| l.get("lastModified"))
            .and_then(Json::as_i64)
        else {
            continue;
        };
        checked += 1;
        let age_days = (now - last_mod).max(0) as f64 / 86_400.0;
        println!("  {name:<20} {age_days:6.2} d");
        if age_days > grace_days as f64 {
            findings.push(Finding {
                rule: "outdated-input",
                at: format!("flake.lock input {name}"),
                found: format!("{age_days:.2} days old"),
                expected: format!("at most {grace_days} days old"),
                why: "Stale flake inputs drift away from security fixes and upstream nixpkgs.",
                fix: "Run nix flake update, verify all gates, commit and push.".to_owned(),
            });
        }
    }

    emit_outcome(
        "outdated",
        &format!("{checked} flake input(s)"),
        &findings,
        started,
    )
}

fn install_hooks_in_dir(hooks_dir: &Path, pairs: &[(&str, &str)]) -> Result<(), String> {
    fs::create_dir_all(hooks_dir)
        .map_err(|err| format!("failed to create {}: {err}", hooks_dir.display()))?;
    for &(name, target) in pairs {
        let link_path = hooks_dir.join(name);
        if fs::read_link(&link_path).ok().as_deref() == Some(Path::new(target)) {
            continue;
        }
        if fs::symlink_metadata(&link_path).is_ok() {
            fs::remove_file(&link_path)
                .map_err(|err| format!("failed to replace {}: {err}", link_path.display()))?;
        }
        symlink(target, &link_path)
            .map_err(|err| format!("failed to link {}: {err}", link_path.display()))?;
        println!("installed {name} hook -> {target}");
    }
    Ok(())
}

fn run_install_hooks(specs: &[String]) -> ExitCode {
    let Ok(git_dir_raw) = git_output(&["rev-parse", "--git-dir"]) else {
        return ExitCode::SUCCESS;
    };
    let git_dir = git_dir_raw.trim();
    if git_dir.is_empty() {
        return ExitCode::SUCCESS;
    }

    let mut pairs = Vec::with_capacity(specs.len());
    for spec in specs {
        let Some((name, target)) = spec.split_once('=') else {
            eprintln!("nixos-lint: expected <name>=<target>, found '{spec}'");
            return ExitCode::from(2);
        };
        if name.is_empty() || target.is_empty() {
            eprintln!("nixos-lint: expected non-empty <name>=<target>, found '{spec}'");
            return ExitCode::from(2);
        }
        pairs.push((name, target));
    }

    let hooks_dir = Path::new(git_dir).join("hooks");
    match install_hooks_in_dir(&hooks_dir, &pairs) {
        Ok(()) => ExitCode::SUCCESS,
        Err(err) => {
            eprintln!("nixos-lint: {err}");
            ExitCode::FAILURE
        }
    }
}

fn collect_rs_files(root: &Path, dir: &Path, out: &mut Vec<String>) -> Result<(), String> {
    let entries =
        fs::read_dir(dir).map_err(|err| format!("failed to read {}: {err}", dir.display()))?;
    for entry in entries {
        let path = entry
            .map_err(|err| format!("failed to inspect {}: {err}", dir.display()))?
            .path();
        let meta = fs::symlink_metadata(&path)
            .map_err(|err| format!("failed to stat {}: {err}", path.display()))?;
        if meta.file_type().is_symlink() {
            continue;
        }
        if meta.is_dir() {
            collect_rs_files(root, &path, out)?;
        } else if path.extension().and_then(|e| e.to_str()) == Some("rs") {
            let rel = path
                .strip_prefix(root)
                .unwrap_or(&path)
                .to_string_lossy()
                .into_owned();
            out.push(rel);
        }
    }
    Ok(())
}

fn diff_rust_inventory(actual: &[String], expected: &[String]) -> Vec<Finding> {
    let actual_set: HashSet<&str> = actual.iter().map(String::as_str).collect();
    let expected_set: HashSet<&str> = expected.iter().map(String::as_str).collect();
    let mut findings = Vec::new();
    for path in actual {
        if !expected_set.contains(path.as_str()) {
            findings.push(Finding {
                rule: "rust-inventory",
                at: format!("rust/{path}"),
                found: "unlisted Rust source file".to_owned(),
                expected: "listed in nix/flake/checks.nix".to_owned(),
                why: WHY_INVENTORY,
                fix: "Add this path to jsonBinSources or plainBinSources in nix/flake/checks.nix."
                    .to_owned(),
            });
        }
    }
    for path in expected {
        if !actual_set.contains(path.as_str()) {
            findings.push(Finding {
                rule: "rust-inventory",
                at: format!("rust/{path}"),
                found: "listed in nix/flake/checks.nix but missing on disk".to_owned(),
                expected: "an existing Rust source file".to_owned(),
                why: WHY_INVENTORY,
                fix: "Remove the stale entry from nix/flake/checks.nix.".to_owned(),
            });
        }
    }
    findings
}

fn run_rust_fmt(rust_dir: &Path, edition: &str, started: Instant) -> ExitCode {
    let mut files = Vec::new();
    if let Err(err) = collect_rs_files(rust_dir, rust_dir, &mut files) {
        eprintln!("nixos-lint: {err}");
        return ExitCode::from(2);
    }
    files.sort();
    if files.is_empty() {
        eprintln!(
            "nixos-lint: no Rust files found under {}",
            rust_dir.display()
        );
        return ExitCode::from(2);
    }

    let mut cmd = Command::new(RUSTFMT_BIN);
    cmd.args(["--edition", edition, "--check"]);
    for rel in &files {
        cmd.arg(rust_dir.join(rel));
    }

    match cmd.status() {
        Ok(status) if status.success() => {
            let secs = started.elapsed().as_secs_f64();
            println!("rust-fmt: ok, {} files in {secs:.2} s", files.len());
            ExitCode::SUCCESS
        }
        Ok(_) => ExitCode::FAILURE,
        Err(err) => {
            eprintln!("nixos-lint: failed to run {RUSTFMT_BIN}: {err}");
            ExitCode::from(2)
        }
    }
}

fn json_string_list(obj: &Json, key: &str) -> Result<Vec<String>, String> {
    let Some(items) = obj.get(key).and_then(Json::as_array) else {
        return Err(format!("clippy manifest missing array '{key}'"));
    };
    let mut out = Vec::with_capacity(items.len());
    for item in items {
        let Some(s) = item.as_str() else {
            return Err(format!("clippy manifest '{key}' contains non-string entry"));
        };
        out.push(s.to_owned());
    }
    Ok(out)
}

fn json_string(obj: &Json, key: &str) -> Result<String, String> {
    obj.get(key)
        .and_then(Json::as_str)
        .map(str::to_owned)
        .ok_or_else(|| format!("clippy manifest missing string '{key}'"))
}

struct TempDirGuard {
    path: PathBuf,
}

impl Drop for TempDirGuard {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.path);
    }
}

fn run_clippy_driver(args: &[String], src: &str) -> Result<(), String> {
    let status = Command::new(CLIPPY_BIN)
        .args(args)
        .status()
        .map_err(|err| format!("failed to run {CLIPPY_BIN} on {src}: {err}"))?;
    if status.success() {
        Ok(())
    } else {
        Err(format!("clippy-driver failed on {src} ({status})"))
    }
}

fn run_rust_clippy(rust_dir: &Path, manifest_path: &Path, started: Instant) -> ExitCode {
    let raw = match fs::read(manifest_path) {
        Ok(bytes) => bytes,
        Err(err) => {
            eprintln!(
                "nixos-lint: failed to read {}: {err}",
                manifest_path.display()
            );
            return ExitCode::from(2);
        }
    };
    let Some(manifest) = parse_json(&raw) else {
        eprintln!("nixos-lint: invalid JSON in {}", manifest_path.display());
        return ExitCode::from(2);
    };

    let parsed = (|| -> Result<_, String> {
        Ok((
            json_string(&manifest, "edition")?,
            json_string_list(&manifest, "cfgFlags")?,
            json_string_list(&manifest, "clippyFlags")?,
            json_string(&manifest, "jsonLib")?,
            json_string(&manifest, "libSrc")?,
            json_string_list(&manifest, "jsonBins")?,
            json_string_list(&manifest, "plainBins")?,
            json_string_list(&manifest, "harnessJsonBins")?,
            json_string_list(&manifest, "harnessPlainBins")?,
        ))
    })();

    let (
        edition,
        cfg_flags,
        clippy_flags,
        json_lib,
        lib_src,
        json_bins,
        plain_bins,
        harness_json_bins,
        harness_plain_bins,
    ) = match parsed {
        Ok(v) => v,
        Err(err) => {
            eprintln!("nixos-lint: {err}");
            return ExitCode::from(2);
        }
    };

    let mut actual = Vec::new();
    if let Err(err) = collect_rs_files(rust_dir, rust_dir, &mut actual) {
        eprintln!("nixos-lint: {err}");
        return ExitCode::from(2);
    }
    actual.sort();

    let mut expected = Vec::with_capacity(1 + json_bins.len() + plain_bins.len());
    expected.push(lib_src.clone());
    expected.extend(json_bins.iter().cloned());
    expected.extend(plain_bins.iter().cloned());
    expected.sort();

    let inventory_findings = diff_rust_inventory(&actual, &expected);
    if !inventory_findings.is_empty() {
        return emit_outcome(
            "rust-clippy",
            &format!("{} Rust files", actual.len()),
            &inventory_findings,
            started,
        );
    }

    let scratch_dir = env::temp_dir().join(format!(
        "nixos-lint-clippy-{}-{}",
        std::process::id(),
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_or(0, |d| d.as_nanos())
    ));
    if let Err(err) = fs::create_dir_all(&scratch_dir) {
        eprintln!(
            "nixos-lint: failed to create {}: {err}",
            scratch_dir.display()
        );
        return ExitCode::from(2);
    }
    let _scratch_guard = TempDirGuard {
        path: scratch_dir.clone(),
    };

    let mut common = vec![
        "--emit=metadata".to_owned(),
        "--edition".to_owned(),
        edition,
    ];
    common.extend(cfg_flags);
    common.extend(clippy_flags);

    let extern_arg = format!("nixos_json={json_lib}");
    let run_target = |crate_type: &str,
                      src: &str,
                      use_json: bool,
                      harness: bool,
                      out_name: &str|
     -> Result<(), String> {
        let mut args = vec!["--crate-type".to_owned(), crate_type.to_owned()];
        args.extend(common.iter().cloned());
        if use_json {
            args.push("--extern".to_owned());
            args.push(extern_arg.clone());
        }
        if harness {
            args.push("--cfg".to_owned());
            args.push("harness".to_owned());
        }
        args.push("-o".to_owned());
        args.push(scratch_dir.join(out_name).to_string_lossy().into_owned());
        args.push(rust_dir.join(src).to_string_lossy().into_owned());
        run_clippy_driver(&args, src)
    };

    let mut targets = 0usize;
    if let Err(err) = run_target("rlib", &lib_src, false, false, "json.rmeta") {
        eprintln!("nixos-lint: {err}");
        return ExitCode::FAILURE;
    }
    targets += 1;

    for src in &json_bins {
        if let Err(err) = run_target("bin", src, true, false, "out.rmeta") {
            eprintln!("nixos-lint: {err}");
            return ExitCode::FAILURE;
        }
        targets += 1;
    }
    for src in &harness_json_bins {
        if let Err(err) = run_target("bin", src, true, true, "out.rmeta") {
            eprintln!("nixos-lint: {err}");
            return ExitCode::FAILURE;
        }
        targets += 1;
    }
    for src in &plain_bins {
        if let Err(err) = run_target("bin", src, false, false, "out.rmeta") {
            eprintln!("nixos-lint: {err}");
            return ExitCode::FAILURE;
        }
        targets += 1;
    }
    for src in &harness_plain_bins {
        if let Err(err) = run_target("bin", src, false, true, "out.rmeta") {
            eprintln!("nixos-lint: {err}");
            return ExitCode::FAILURE;
        }
        targets += 1;
    }

    let secs = started.elapsed().as_secs_f64();
    println!("rust-clippy: ok, {targets} targets in {secs:.2} s");
    ExitCode::SUCCESS
}

fn main() -> ExitCode {
    let started = Instant::now();
    let args: Vec<String> = env::args().collect();
    let Some(cmd) = args.get(1).map(String::as_str) else {
        eprintln!(
            "usage: nixos-lint <sources|commit-msg|commits|pre-push|outdated|install-hooks|rust-fmt|rust-clippy> [args]"
        );
        return ExitCode::from(2);
    };

    match cmd {
        "sources" => {
            let root = PathBuf::from(args.get(2).map_or(".", String::as_str));
            let mut count = 0usize;
            let mut findings = Vec::new();
            walk_sources(&root, &root, &mut count, &mut findings);
            emit_outcome(
                "source-lint",
                &format!("{count} files under {}", root.display()),
                &findings,
                started,
            )
        }
        "commit-msg" => {
            let Some(file) = args.get(2) else {
                eprintln!("usage: nixos-lint commit-msg <file>");
                return ExitCode::from(2);
            };
            let raw = match fs::read_to_string(file) {
                Ok(text) => text,
                Err(err) => {
                    eprintln!("nixos-lint: failed to read {file}: {err}");
                    return ExitCode::from(2);
                }
            };
            let findings = check_commit_message("new commit", &raw);
            emit_outcome("commitlint", "new commit message", &findings, started)
        }
        "commits" => {
            let Some(range) = args.get(2) else {
                eprintln!("usage: nixos-lint commits <range>");
                return ExitCode::from(2);
            };
            let mut findings = Vec::new();
            match check_commit_range(range, &mut findings) {
                Ok(n) => emit_outcome(
                    "commitlint",
                    &format!("{n} commit(s) in {range}"),
                    &findings,
                    started,
                ),
                Err(err) => {
                    eprintln!("nixos-lint: {err}");
                    ExitCode::from(2)
                }
            }
        }
        "pre-push" => {
            let remote = args.get(2).map_or("origin", String::as_str);
            run_pre_push(remote, started)
        }
        "outdated" => {
            let mut dir = PathBuf::from(".");
            let mut grace_days = 7i64;
            let mut idx = 2usize;
            while idx < args.len() {
                if args[idx] == "--grace-days" {
                    let Some(val) = args.get(idx + 1).and_then(|v| v.parse::<i64>().ok()) else {
                        eprintln!("nixos-lint: --grace-days requires an integer value");
                        return ExitCode::from(2);
                    };
                    if val < 0 {
                        eprintln!("nixos-lint: --grace-days must be non-negative");
                        return ExitCode::from(2);
                    }
                    grace_days = val;
                    idx += 2;
                    continue;
                }
                dir = PathBuf::from(&args[idx]);
                idx += 1;
            }
            run_outdated(&dir, grace_days, started)
        }
        "install-hooks" => run_install_hooks(&args[2..]),
        "rust-fmt" => {
            let (Some(dir), Some(edition)) = (args.get(2), args.get(3)) else {
                eprintln!("usage: nixos-lint rust-fmt <rust-dir> <edition>");
                return ExitCode::from(2);
            };
            run_rust_fmt(Path::new(dir), edition, started)
        }
        "rust-clippy" => {
            let (Some(dir), Some(manifest)) = (args.get(2), args.get(3)) else {
                eprintln!("usage: nixos-lint rust-clippy <rust-dir> <manifest.json>");
                return ExitCode::from(2);
            };
            run_rust_clippy(Path::new(dir), Path::new(manifest), started)
        }
        other => {
            eprintln!("nixos-lint: unknown command '{other}'");
            ExitCode::from(2)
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

    #[test]
    fn validates_commit_subjects() {
        let rules = |msg: &str| -> Vec<&str> {
            check_commit_message("test", msg)
                .into_iter()
                .map(|f| f.rule)
                .collect()
        };
        assert!(rules("services/pihole: talk to api directly in rust\n").is_empty());
        assert!(rules("parts/{checks,shell}: wire commit-msg hook\n").is_empty());
        assert_eq!(rules("services/pihole: Talk to API"), ["summary-case"]);
        assert_eq!(
            rules("services/pihole: remove the old file"),
            ["summary-words"]
        );
        assert_eq!(rules("services/pihole: drop old file"), ["summary-words"]);
        assert_eq!(
            rules("services/pihole: rewrite in safe rust"),
            ["summary-words"]
        );
        assert_eq!(
            rules("services/pihole: add check."),
            ["summary-punctuation"]
        );
        assert_eq!(rules("services/pihole: add check\n\nbody line"), ["body"]);
        assert_eq!(
            rules("fixup! services/pihole: add check"),
            ["work-in-progress"]
        );
        assert_eq!(rules("unknown/scope: add check"), ["scope-syntax"]);
    }

    #[test]
    fn installs_and_updates_git_hook_symlinks() {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = env::temp_dir().join(format!("nixos-lint-hooks-{}-{nanos}", std::process::id()));
        let hooks = dir.join("hooks");

        install_hooks_in_dir(&hooks, &[("pre-commit", "/bin/a"), ("pre-push", "/bin/b")]).unwrap();
        assert_eq!(
            fs::read_link(hooks.join("pre-commit")).unwrap(),
            Path::new("/bin/a")
        );
        assert_eq!(
            fs::read_link(hooks.join("pre-push")).unwrap(),
            Path::new("/bin/b")
        );

        install_hooks_in_dir(&hooks, &[("pre-commit", "/bin/c")]).unwrap();
        assert_eq!(
            fs::read_link(hooks.join("pre-commit")).unwrap(),
            Path::new("/bin/c")
        );

        let _ = fs::remove_dir_all(dir);
    }

    #[test]
    fn detects_rust_inventory_drift() {
        let actual = vec!["a.rs".to_owned(), "b.rs".to_owned()];
        let expected = vec!["a.rs".to_owned(), "c.rs".to_owned()];
        let findings = diff_rust_inventory(&actual, &expected);
        assert_eq!(findings.len(), 2);
        assert!(findings.iter().all(|f| f.rule == "rust-inventory"));
        assert!(diff_rust_inventory(&actual, &actual).is_empty());
    }
}
