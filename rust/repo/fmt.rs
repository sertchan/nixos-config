#![forbid(unsafe_code)]

use std::env;
use std::os::unix::process::CommandExt;
use std::process::{self, Command};

const TREEFMT_BIN: &str = match option_env!("TREEFMT_BIN") {
    Some(v) => v,
    None => "treefmt",
};

const GIT_BIN: &str = match option_env!("GIT_BIN") {
    Some(v) => v,
    None => "git",
};

const TREEFMT_CONFIG: &str = match option_env!("TREEFMT_CONFIG") {
    Some(v) => v,
    None => "nix/flake/treefmt.toml",
};

const TOOL_PATH: &str = match option_env!("TOOL_PATH") {
    Some(v) => v,
    None => "",
};

fn repo_root() -> String {
    Command::new(GIT_BIN)
        .args(["rev-parse", "--show-toplevel"])
        .output()
        .ok()
        .filter(|out| out.status.success())
        .and_then(|out| String::from_utf8(out.stdout).ok())
        .map(|s| s.trim().to_owned())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| {
            env::current_dir()
                .map(|p| p.to_string_lossy().into_owned())
                .unwrap_or_else(|_| ".".to_owned())
        })
}

fn main() {
    let root = repo_root();
    let mut cmd = Command::new(TREEFMT_BIN);
    if !TOOL_PATH.is_empty() {
        cmd.env("PATH", TOOL_PATH);
    }
    let err = cmd
        .args([
            "--config-file",
            TREEFMT_CONFIG,
            "--tree-root",
            &root,
            "--no-cache",
        ])
        .args(env::args().skip(1))
        .exec();
    eprintln!("failed to exec treefmt: {err}");
    process::exit(1);
}
