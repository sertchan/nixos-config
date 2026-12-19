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
    let remote = env::args().nth(1).unwrap_or_else(|| "origin".to_owned());

    let ok = Command::new(LINT_BIN)
        .args(["pre-push", &remote])
        .status()
        .is_ok_and(|s| s.success());
    let secs = started.elapsed().as_secs_f64();

    if ok {
        println!("pre-push: passed in {secs:.2} s");
        ExitCode::SUCCESS
    } else {
        eprintln!();
        eprintln!("pre-push: refused in {secs:.2} s. Fix the findings above and push again.");
        ExitCode::FAILURE
    }
}
