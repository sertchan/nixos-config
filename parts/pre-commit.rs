#![forbid(unsafe_code)]

use std::env;
use std::process::{self, Command};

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

fn staged_files(patterns: &[&str]) -> Vec<String> {
    Command::new(GIT_BIN)
        .args([
            "diff",
            "--cached",
            "--name-only",
            "--diff-filter=ACMR",
            "--",
        ])
        .args(patterns)
        .output()
        .ok()
        .filter(|out| out.status.success())
        .and_then(|out| String::from_utf8(out.stdout).ok())
        .map(|text| {
            text.lines()
                .filter(|line| !line.is_empty())
                .map(str::to_owned)
                .collect()
        })
        .unwrap_or_default()
}

fn run_ok(bin: &str, prefix: &[&str], files: &[String]) -> bool {
    Command::new(bin)
        .args(prefix)
        .args(files)
        .status()
        .is_ok_and(|s| s.success())
}

fn main() {
    let root = Command::new(GIT_BIN)
        .args(["rev-parse", "--show-toplevel"])
        .output()
        .ok()
        .filter(|out| out.status.success())
        .and_then(|out| String::from_utf8(out.stdout).ok())
        .map(|s| s.trim().to_owned())
        .unwrap_or_else(|| process::exit(1));

    if env::set_current_dir(&root).is_err() {
        process::exit(1);
    }

    let nix_files = staged_files(&["*.nix"]);
    let lua_files = staged_files(&["*.lua"]);
    let rs_files = staged_files(&["*.rs"]);
    let legacy_files = staged_files(&["*.sh", "*.c", "*.awk", "*.jq"]);

    if nix_files.is_empty()
        && lua_files.is_empty()
        && rs_files.is_empty()
        && legacy_files.is_empty()
    {
        return;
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
        if !run_ok(STATIX_BIN, &["check", "."], &[]) {
            failed = true;
        }
        if !run_ok(DEADNIX_BIN, &["--fail"], &nix_files) {
            failed = true;
        }
    }

    if !lua_files.is_empty() && !run_ok(STYLUA_BIN, &["--check"], &lua_files) {
        failed = true;
    }

    if !rs_files.is_empty() && !run_ok(RUSTFMT_BIN, &["--edition", "2021", "--check"], &rs_files) {
        failed = true;
    }

    if failed {
        println!();
        println!("pre-commit failed. Run 'nix fmt' and fix the reports above, then stage again.");
        process::exit(1);
    }
}
