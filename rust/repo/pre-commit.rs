#![forbid(unsafe_code)]

use std::env;
use std::process::{Command, ExitCode};
use std::time::Instant;

const GIT_BIN: &str = match option_env!("GIT_BIN") {
    Some(v) => v,
    None => "git",
};

const ALEJANDRA_BIN: &str = match option_env!("ALEJANDRA_BIN") {
    Some(v) => v,
    None => "alejandra",
};

const STATIX_BIN: &str = match option_env!("STATIX_BIN") {
    Some(v) => v,
    None => "statix",
};

const STATIX_CONFIG: &str = match option_env!("STATIX_CONFIG") {
    Some(v) => v,
    None => "nix/flake/statix.toml",
};

const DEADNIX_BIN: &str = match option_env!("DEADNIX_BIN") {
    Some(v) => v,
    None => "deadnix",
};

const RUSTFMT_BIN: &str = match option_env!("RUSTFMT_BIN") {
    Some(v) => v,
    None => "rustfmt",
};

const STYLUA_BIN: &str = match option_env!("STYLUA_BIN") {
    Some(v) => v,
    None => "stylua",
};

const LINT_BIN: &str = match option_env!("LINT_BIN") {
    Some(v) => v,
    None => "nixos-lint",
};

const GITLEAKS_BIN: &str = match option_env!("GITLEAKS_BIN") {
    Some(v) => v,
    None => "gitleaks",
};

const TYPOS_BIN: &str = match option_env!("TYPOS_BIN") {
    Some(v) => v,
    None => "typos",
};

const TYPOS_CONFIG: &str = match option_env!("TYPOS_CONFIG") {
    Some(v) => v,
    None => "nix/flake/typos.toml",
};

fn staged_files() -> Result<Vec<String>, String> {
    let out = Command::new(GIT_BIN)
        .args([
            "diff",
            "--cached",
            "--name-only",
            "--diff-filter=ACMR",
            "-z",
        ])
        .output()
        .map_err(|err| format!("git diff --cached failed: {err}"))?;
    if !out.status.success() {
        return Err(format!("git diff --cached exited with {}", out.status));
    }
    let mut files = Vec::new();
    for entry in out.stdout.split(|&b| b == 0) {
        if entry.is_empty() {
            continue;
        }
        let path = String::from_utf8(entry.to_vec())
            .map_err(|err| format!("non-utf8 staged path: {err}"))?;
        files.push(path);
    }
    Ok(files)
}

fn has_ext(path: &str, ext: &str) -> bool {
    std::path::Path::new(path)
        .extension()
        .and_then(|s| s.to_str())
        == Some(ext)
}

fn run_ok(bin: &str, prefix: &[&str], files: &[String]) -> bool {
    Command::new(bin)
        .args(prefix)
        .args(files)
        .status()
        .is_ok_and(|s| s.success())
}

fn main() -> ExitCode {
    let started = Instant::now();
    let Some(root) = Command::new(GIT_BIN)
        .args(["rev-parse", "--show-toplevel"])
        .output()
        .ok()
        .filter(|out| out.status.success())
        .and_then(|out| String::from_utf8(out.stdout).ok())
        .map(|s| s.trim().to_owned())
    else {
        return ExitCode::FAILURE;
    };

    if env::set_current_dir(&root).is_err() {
        return ExitCode::FAILURE;
    }

    let all_staged = match staged_files() {
        Ok(files) => files,
        Err(err) => {
            eprintln!("pre-commit: {err}");
            return ExitCode::FAILURE;
        }
    };

    let mut nix_files = Vec::new();
    let mut lua_files = Vec::new();
    let mut rs_files = Vec::new();
    let mut legacy_files = Vec::new();
    for path in all_staged {
        if has_ext(&path, "nix") {
            nix_files.push(path);
        } else if has_ext(&path, "lua") {
            lua_files.push(path);
        } else if has_ext(&path, "rs") {
            rs_files.push(path);
        } else if has_ext(&path, "sh")
            || has_ext(&path, "c")
            || has_ext(&path, "awk")
            || has_ext(&path, "jq")
        {
            legacy_files.push(path);
        }
    }

    let mut failed = false;

    if !legacy_files.is_empty() {
        for path in &legacy_files {
            eprintln!("disallowed legacy file staged: {path}");
        }
        failed = true;
    }

    if !nix_files.is_empty() {
        if !run_ok(ALEJANDRA_BIN, &["--check"], &nix_files) {
            failed = true;
        }
        if !run_ok(STATIX_BIN, &["check", "-c", STATIX_CONFIG, "."], &[]) {
            failed = true;
        }
        if !run_ok(DEADNIX_BIN, &["--fail"], &nix_files) {
            failed = true;
        }
    }

    if !lua_files.is_empty() && !run_ok(STYLUA_BIN, &["--check"], &lua_files) {
        failed = true;
    }

    if !rs_files.is_empty() && !run_ok(RUSTFMT_BIN, &["--edition", "2024", "--check"], &rs_files) {
        failed = true;
    }

    if !run_ok(LINT_BIN, &["sources", "."], &[]) {
        failed = true;
    }

    if !run_ok(TYPOS_BIN, &["--config", TYPOS_CONFIG, "."], &[]) {
        failed = true;
    }

    if !run_ok(
        GITLEAKS_BIN,
        &["protect", "--staged", "--no-banner", "--redact"],
        &[],
    ) {
        failed = true;
    }

    let secs = started.elapsed().as_secs_f64();
    if failed {
        eprintln!();
        eprintln!(
            "pre-commit: failed in {secs:.2} s. Run 'nix fmt' and fix the reports above, then stage again."
        );
        ExitCode::FAILURE
    } else {
        println!("pre-commit: passed in {secs:.2} s");
        ExitCode::SUCCESS
    }
}
