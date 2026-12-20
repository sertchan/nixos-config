use super::Finding;

const MAX_SUBJECT: usize = 72;
const WHY_FORMAT: &str = "use <scope>: <summary> so git log is easy to scan";
const WHY_SCOPE: &str = "scope must match a real part of the repo";
const WHY_CASE: &str = "keep commit subjects all lowercase";
const WHY_WORDS: &str = "skip filler words (the, drop, safe rust)";
const WHY_PUNCT: &str = "no trailing period, semicolon or em dash in subjects";
const WHY_LENGTH: &str = "keep commit subjects at 72 chars or less";
const WHY_SPACING: &str = "no double or trailing spaces in subjects";
const WHY_BODY: &str = "subject line only, no commit body";
const WHY_WIP: &str = "squash wip or fixup commits before pushing";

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
            | "systems"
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

pub(super) fn check_commit_message(place: &str, raw: &str) -> Vec<Finding> {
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

#[cfg(test)]
mod tests {
    use super::*;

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
}
