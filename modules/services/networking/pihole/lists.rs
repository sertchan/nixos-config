#![forbid(unsafe_code)]

use std::collections::HashSet;
use std::fs;
use std::io::Write as _;
use std::path::Path;
use std::process::{self, Command, Stdio};
use std::thread;
use std::time::Duration;

const CURL_BIN: &str = match option_env!("CURL_BIN") {
    Some(v) => v,
    None => "curl",
};

const JQ_BIN: &str = match option_env!("JQ_BIN") {
    Some(v) => v,
    None => "jq",
};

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

const API_BASE: &str = match option_env!("PIHOLE_API") {
    Some(v) => v,
    None => "http://127.0.0.1:8053/api",
};

const CLI_PW_PATH: &str = match option_env!("PIHOLE_CLI_PW") {
    Some(v) => v,
    None => "/etc/pihole/cli_pw",
};

const DECLARED_PATH: &str = match option_env!("PIHOLE_DECLARED_LISTS") {
    Some(v) => v,
    None => "",
};

const FTL_UNIT: &str = match option_env!("FTL_UNIT") {
    Some(v) => v,
    None => "pihole-ftl.service",
};

fn url_encode(input: &str) -> String {
    let mut out = String::with_capacity(input.len() * 2);
    for byte in input.bytes() {
        if byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'_' | b'.' | b'~') {
            out.push(byte as char);
        } else {
            out.push_str(&format!("%{byte:02X}"));
        }
    }
    out
}

fn compute_diff(present: &[String], declared: &[String]) -> (Vec<String>, Vec<String>) {
    let declared_set: HashSet<&str> = declared.iter().map(String::as_str).collect();
    let present_set: HashSet<&str> = present.iter().map(String::as_str).collect();

    let to_remove = present
        .iter()
        .filter(|addr| !addr.is_empty() && !declared_set.contains(addr.as_str()))
        .cloned()
        .collect();

    let to_add = declared
        .iter()
        .filter(|addr| !addr.is_empty() && !present_set.contains(addr.as_str()))
        .cloned()
        .collect();

    (to_remove, to_add)
}

fn run_with_stdin(bin: &str, args: &[&str], input: &[u8]) -> std::io::Result<String> {
    let mut child = Command::new(bin)
        .args(args)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()?;
    if let Some(mut stdin) = child.stdin.take() {
        stdin.write_all(input)?;
    }
    let out = child.wait_with_output()?;
    if !out.status.success() {
        return Err(std::io::Error::other(format!(
            "{bin} exited with {}",
            out.status
        )));
    }
    String::from_utf8(out.stdout).map_err(|err| std::io::Error::other(err.to_string()))
}

struct Session {
    sid: String,
}

impl Session {
    fn curl_authed(
        &self,
        method: &str,
        url: &str,
        json_body: Option<&str>,
    ) -> std::io::Result<String> {
        let mut config = format!(
            "header = \"sid: {}\"\n",
            self.sid.replace('\\', "\\\\").replace('"', "\\\"")
        );
        if let Some(body) = json_body {
            config.push_str(&format!(
                "data = \"{}\"\n",
                body.replace('\\', "\\\\").replace('"', "\\\"")
            ));
        }
        run_with_stdin(
            CURL_BIN,
            &[
                "--silent",
                "--show-error",
                "--connect-timeout",
                "5",
                "--max-time",
                "15",
                "--fail",
                "-X",
                method,
                "-K",
                "-",
                url,
            ],
            config.as_bytes(),
        )
    }
}

impl Drop for Session {
    fn drop(&mut self) {
        let _ = self.curl_authed("DELETE", &format!("{API_BASE}/auth"), None);
    }
}

fn wait_ready() -> bool {
    let pw = Path::new(CLI_PW_PATH);
    let auth_url = format!("{API_BASE}/auth");
    for _ in 0..60 {
        let api_ok = Command::new(CURL_BIN)
            .args([
                "--silent",
                "--connect-timeout",
                "2",
                "--max-time",
                "5",
                "-o",
                "/dev/null",
                &auth_url,
            ])
            .status()
            .is_ok_and(|s| s.success());
        let pw_ok = fs::metadata(pw).is_ok_and(|m| m.is_file() && m.len() > 0);
        if api_ok && pw_ok {
            return true;
        }
        thread::sleep(Duration::from_secs(1));
    }
    false
}

fn authenticate() -> std::io::Result<Session> {
    let payload = Command::new(JQ_BIN)
        .args([
            "-nc",
            "--rawfile",
            "password",
            CLI_PW_PATH,
            "{password: ($password | rtrimstr(\"\\n\"))}",
        ])
        .output()?;
    if !payload.status.success() {
        return Err(std::io::Error::other("failed to encode cli_pw"));
    }

    let response = run_with_stdin(
        CURL_BIN,
        &[
            "--silent",
            "--show-error",
            "--connect-timeout",
            "5",
            "--max-time",
            "15",
            "--fail",
            "-X",
            "POST",
            &format!("{API_BASE}/auth"),
            "--data",
            "@-",
        ],
        &payload.stdout,
    )?;

    let sid = run_with_stdin(
        JQ_BIN,
        &["-er", ".session.sid // empty"],
        response.as_bytes(),
    )?;
    let sid = sid.trim().to_owned();
    if sid.is_empty() {
        return Err(std::io::Error::other("empty Pi-hole session id"));
    }
    Ok(Session { sid })
}

fn reconcile() -> std::io::Result<()> {
    if !wait_ready() {
        return Err(std::io::Error::other(
            "Pi-hole API or cli_pw did not become ready in time",
        ));
    }

    let session = authenticate()?;
    let lists_url = format!("{API_BASE}/lists?type=block");
    let present_json = session.curl_authed("GET", &lists_url, None)?;
    let present_raw = run_with_stdin(JQ_BIN, &["-r", ".lists[].address"], present_json.as_bytes())?;
    let present: Vec<String> = present_raw
        .lines()
        .filter(|l| !l.is_empty())
        .map(str::to_owned)
        .collect();

    let declared_text = fs::read_to_string(DECLARED_PATH)?;
    let declared: Vec<String> = declared_text
        .lines()
        .filter(|l| !l.is_empty())
        .map(str::to_owned)
        .collect();

    let (to_remove, to_add) = compute_diff(&present, &declared);
    let mut changed = false;

    for addr in &to_remove {
        let encoded = url_encode(addr);
        let url = format!("{API_BASE}/lists/{encoded}?type=block");
        session.curl_authed("DELETE", &url, None)?;
        println!("removed {addr}");
        changed = true;
    }

    for addr in &to_add {
        let body = Command::new(JQ_BIN)
            .args([
                "-nc",
                "--arg",
                "address",
                addr,
                "{address: $address, type: \"block\", enabled: true, comment: \"\"}",
            ])
            .output()?;
        if !body.status.success() {
            return Err(std::io::Error::other("failed to encode list entry"));
        }
        let body_str =
            String::from_utf8(body.stdout).map_err(|e| std::io::Error::other(e.to_string()))?;
        session.curl_authed("POST", &lists_url, Some(body_str.trim()))?;
        println!("added {addr}");
        changed = true;
    }

    if changed {
        let gravity = Command::new(PIHOLE_BIN).arg("-g").status()?;
        if !gravity.success() {
            return Err(std::io::Error::other("pihole -g failed"));
        }
        let pid_out = Command::new(SYSTEMCTL_BIN)
            .args(["show", "--property", "MainPID", "--value", FTL_UNIT])
            .output()?;
        if let Ok(pid) = String::from_utf8_lossy(&pid_out.stdout)
            .trim()
            .parse::<u32>()
        {
            if pid > 0 {
                let _ = Command::new(KILL_BIN)
                    .args(["-s", "SIGRTMIN", &pid.to_string()])
                    .status();
            }
        }
    }

    Ok(())
}

fn main() {
    if let Err(err) = reconcile() {
        eprintln!("{err}");
        process::exit(1);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn computes_blocklist_additions_and_removals() {
        let present = vec![
            "file:///a.txt".to_owned(),
            "https://old.test/list".to_owned(),
        ];
        let declared = vec!["file:///a.txt".to_owned(), "file:///b.txt".to_owned()];
        let (remove, add) = compute_diff(&present, &declared);
        assert_eq!(remove, vec!["https://old.test/list"]);
        assert_eq!(add, vec!["file:///b.txt"]);
    }

    #[test]
    fn url_encodes_blocklist_addresses() {
        assert_eq!(
            url_encode("file:///run/pihole-local-lists/adblock/ads.txt"),
            "file%3A%2F%2F%2Frun%2Fpihole-local-lists%2Fadblock%2Fads.txt"
        );
    }
}
