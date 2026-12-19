#![forbid(unsafe_code)]

use std::env;
use std::process::{Command, ExitCode};
use std::time::Instant;

const LINT_BIN: &str = match option_env!("LINT_BIN") {
    Some(v) => v,
    None => "nixos-lint",
};

fn main() -> ExitCode {
    let started = Instant::now();
    let Some(file) = env::args().nth(1) else {
        eprintln!("commit-msg: missing commit message file");
        return ExitCode::FAILURE;
    };

    let ok = Command::new(LINT_BIN)
        .args(["commit-msg", &file])
        .status()
        .is_ok_and(|s| s.success());
    let secs = started.elapsed().as_secs_f64();

    if ok {
        println!("commit-msg: passed in {secs:.2} s");
        ExitCode::SUCCESS
    } else {
        eprintln!();
        eprintln!("commit-msg: failed in {secs:.2} s, commit was not created.");
        ExitCode::FAILURE
    }
}
