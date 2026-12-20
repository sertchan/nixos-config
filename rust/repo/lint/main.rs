#![forbid(unsafe_code)]

mod commits;
mod git;
mod hooks;
mod lockfile;
mod rust;
mod sources;

use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::time::Instant;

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
            sources::walk_sources(&root, &root, &mut count, &mut findings);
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
            let findings = commits::check_commit_message("new commit", &raw);
            emit_outcome("commitlint", "new commit message", &findings, started)
        }
        "commits" => {
            let Some(range) = args.get(2) else {
                eprintln!("usage: nixos-lint commits <range>");
                return ExitCode::from(2);
            };
            let mut findings = Vec::new();
            match git::check_commit_range(range, &mut findings) {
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
            git::run_pre_push(remote, started)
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
            lockfile::run_outdated(&dir, grace_days, started)
        }
        "install-hooks" => hooks::run_install_hooks(&args[2..]),
        "rust-fmt" => {
            let (Some(dir), Some(edition)) = (args.get(2), args.get(3)) else {
                eprintln!("usage: nixos-lint rust-fmt <rust-dir> <edition>");
                return ExitCode::from(2);
            };
            rust::run_rust_fmt(Path::new(dir), edition, started)
        }
        "rust-clippy" => {
            let (Some(dir), Some(manifest)) = (args.get(2), args.get(3)) else {
                eprintln!("usage: nixos-lint rust-clippy <rust-dir> <manifest.json>");
                return ExitCode::from(2);
            };
            rust::run_rust_clippy(Path::new(dir), Path::new(manifest), started)
        }
        other => {
            eprintln!("nixos-lint: unknown command '{other}'");
            ExitCode::from(2)
        }
    }
}
