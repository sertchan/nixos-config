#![forbid(unsafe_code)]

use std::process::{self, Command};

const PIHOLE_BIN: &str = match option_env!("PIHOLE_BIN") {
    Some(v) => v,
    None => "pihole",
};

const SYSTEMCTL_BIN: &str = match option_env!("SYSTEMCTL_BIN") {
    Some(v) => v,
    None => "systemctl",
};

const KILL_BIN: &str = match option_env!("KILL_BIN") {
    Some(v) => v,
    None => "kill",
};

const FTL_UNIT: &str = match option_env!("FTL_UNIT") {
    Some(v) => v,
    None => "pihole-ftl.service",
};

fn parse_main_pid(output: &str) -> Option<u32> {
    output.trim().parse::<u32>().ok().filter(|&pid| pid > 0)
}

fn main() {
    let status = Command::new(PIHOLE_BIN).arg("-g").status();
    if !status.is_ok_and(|s| s.success()) {
        eprintln!("pihole -g failed");
        process::exit(1);
    }

    let out = match Command::new(SYSTEMCTL_BIN)
        .args(["show", "--property", "MainPID", "--value", FTL_UNIT])
        .output()
    {
        Ok(out) if out.status.success() => out,
        Ok(out) => {
            eprintln!("systemctl show {FTL_UNIT} exited with {}", out.status);
            process::exit(1);
        }
        Err(err) => {
            eprintln!("failed to query {FTL_UNIT} MainPID: {err}");
            process::exit(1);
        }
    };

    if let Some(pid) = parse_main_pid(&String::from_utf8_lossy(&out.stdout)) {
        let sig = Command::new(KILL_BIN)
            .args(["-s", "SIGRTMIN", &pid.to_string()])
            .status();
        if !sig.is_ok_and(|s| s.success()) {
            eprintln!("failed to signal {FTL_UNIT} pid {pid}");
            process::exit(1);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_positive_main_pid_only() {
        assert_eq!(parse_main_pid("1234\n"), Some(1234));
        assert_eq!(parse_main_pid("0\n"), None);
        assert_eq!(parse_main_pid(""), None);
        assert_eq!(parse_main_pid("abc"), None);
    }
}
