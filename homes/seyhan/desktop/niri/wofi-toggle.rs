#![forbid(unsafe_code)]

use std::os::unix::process::CommandExt;
use std::process::{self, Command};

const PKILL_BIN: &str = match option_env!("PKILL_BIN") {
    Some(v) => v,
    None => "pkill",
};

const WOFI_BIN: &str = match option_env!("WOFI_BIN") {
    Some(v) => v,
    None => "wofi",
};

fn main() {
    let killed = Command::new(PKILL_BIN)
        .args(["-x", "wofi"])
        .status()
        .is_ok_and(|status| status.success());
    if killed {
        return;
    }

    let err = Command::new(WOFI_BIN).args(["--show", "drun"]).exec();
    eprintln!("failed to launch wofi: {err}");
    process::exit(1);
}
