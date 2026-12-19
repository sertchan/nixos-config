#![forbid(unsafe_code)]

use std::env;
use std::fs;
use std::path::Path;
use std::process::{self, Command};

const SYSTEMCTL_BIN: &str = match option_env!("SYSTEMCTL_BIN") {
    Some(v) => v,
    None => "systemctl",
};

const CURRENT_DIR: &str = match option_env!("ZAPRET_CURRENT_DIR") {
    Some(v) => v,
    None => "/var/lib/zapret/current",
};

fn is_relevant_event(event: &str) -> bool {
    matches!(
        event,
        "up" | "down" | "vpn-up" | "vpn-down" | "connectivity-change"
    )
}

fn main() {
    let event = env::args().nth(2).unwrap_or_default();
    if !is_relevant_event(&event) {
        return;
    }

    let current = Path::new(CURRENT_DIR);
    let before = fs::canonicalize(current).ok();

    match Command::new(SYSTEMCTL_BIN)
        .args(["start", "zapret-network.service"])
        .status()
    {
        Ok(s) if s.success() => {}
        Ok(s) => {
            eprintln!("systemctl start zapret-network.service exited with {s}");
            process::exit(1);
        }
        Err(err) => {
            eprintln!("failed to start zapret-network.service: {err}");
            process::exit(1);
        }
    }

    let after = fs::canonicalize(current).ok();
    if before != after {
        match Command::new(SYSTEMCTL_BIN)
            .args(["try-restart", "nfqws2@default.service"])
            .status()
        {
            Ok(s) if s.success() => {}
            Ok(s) => {
                eprintln!("systemctl try-restart nfqws2@default.service exited with {s}");
                process::exit(1);
            }
            Err(err) => {
                eprintln!("failed to restart nfqws2@default.service: {err}");
                process::exit(1);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn filters_networkmanager_dispatcher_events() {
        for wanted in ["up", "down", "vpn-up", "vpn-down", "connectivity-change"] {
            assert!(is_relevant_event(wanted));
        }
        for ignored in ["", "pre-up", "hostname", "dhcp4-change"] {
            assert!(!is_relevant_event(ignored));
        }
    }
}
