use super::{Finding, commits::check_commit_message, emit_outcome};
use std::fs::OpenOptions;
use std::io::{self, Read, Write};
use std::process::{Command, ExitCode};
use std::time::{Instant, SystemTime, UNIX_EPOCH};

const GIT_BIN: &str = match option_env!("GIT_BIN") {
    Some(v) => v,
    None => "git",
};
const ZERO_SHA: &str = "0000000000000000000000000000000000000000";
const WHY_MERGE: &str = "keep git history linear";
const WHY_SIGNED: &str = "commits must be gpg-signed for signed-upgrade";
const WHY_EMPTY: &str = "no empty commits";

pub(super) fn git_output(args: &[&str]) -> Result<String, String> {
    let out = Command::new(GIT_BIN)
        .args(args)
        .output()
        .map_err(|e| format!("git failed: {e}"))?;
    if !out.status.success() {
        return Err(format!("git {} exited with {}", args.join(" "), out.status));
    }
    String::from_utf8(out.stdout).map_err(|e| format!("invalid utf-8 from git: {e}"))
}

pub(super) fn check_commit_range(
    range: &str,
    findings: &mut Vec<Finding>,
) -> Result<usize, String> {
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

fn record_evaluation(base: &str, head: &str) -> Result<(), String> {
    let path = git_output(&["rev-parse", "--git-path", "nixos-eval-history.log"])?;
    let path = path.trim_end();
    let tool = option_env!("EVAL_STATS_BIN").unwrap_or("nixos-eval-stats");
    println!("eval-stats: comparing {base} to {head}");
    let output = Command::new(tool)
        .args(["check-revisions", base, head])
        .output()
        .map_err(|err| format!("cannot run {tool}: {err}"))?;
    let stats = String::from_utf8_lossy(&output.stdout);
    print!("{stats}");
    let timestamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|err| err.to_string())?
        .as_secs();
    let entry = format!("{timestamp} {base} {head} {}\n{stats}\n", output.status);
    OpenOptions::new()
        .create(true)
        .append(true)
        .open(path)
        .and_then(|mut file| file.write_all(entry.as_bytes()))
        .map_err(|err| format!("cannot save {path}: {err}"))?;
    if !output.status.success() {
        return Err(String::from_utf8_lossy(&output.stderr).into_owned());
    }
    Ok(())
}

pub(super) fn run_pre_push(remote: &str, started: Instant) -> ExitCode {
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
    let mut main_update = None;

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
                if remote == "origin" && remote_sha != local_sha {
                    main_update = Some((remote_sha, local_sha));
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

    if findings.is_empty()
        && let Some((base, head)) = main_update
        && let Err(err) = record_evaluation(base, head)
    {
        eprintln!("pre-push: performance warning: {err}");
    }
    emit_outcome(
        "pre-push",
        &format!("{total_commits} commit(s) to {remote}"),
        &findings,
        started,
    )
}
