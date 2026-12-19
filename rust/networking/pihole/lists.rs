#![forbid(unsafe_code)]

use nixos_json::{Json, encode_string as encode_json_string, parse as parse_json};
use std::collections::HashSet;
use std::fmt::Write as _;
use std::fs;
use std::io::{Read, Write};
use std::net::{SocketAddr, TcpStream};
use std::path::Path;
use std::process::{self, Command};
use std::thread;
use std::time::Duration;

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

const PIHOLE_ADDR: &str = match option_env!("PIHOLE_ADDR") {
    Some(v) => v,
    None => "127.0.0.1:8053",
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

const MAX_HTTP_BYTES: u64 = 16 * 1024 * 1024;

fn url_encode(input: &str) -> String {
    let mut out = String::with_capacity(input.len() * 2);
    for byte in input.bytes() {
        if byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'_' | b'.' | b'~') {
            out.push(byte as char);
        } else {
            let _ = write!(out, "%{byte:02X}");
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

struct HttpResponse {
    status: u16,
    body: Vec<u8>,
}

fn decode_chunked(raw: &[u8]) -> Option<Vec<u8>> {
    let mut out = Vec::new();
    let mut pos = 0usize;
    loop {
        let crlf = raw[pos..].windows(2).position(|w| w == b"\r\n")?;
        let size_line = std::str::from_utf8(&raw[pos..pos + crlf]).ok()?;
        let size_hex = size_line.split(';').next()?.trim();
        let size = usize::from_str_radix(size_hex, 16).ok()?;
        pos += crlf + 2;
        if size == 0 {
            return Some(out);
        }
        let end = pos.checked_add(size)?;
        out.extend_from_slice(raw.get(pos..end)?);
        pos = end;
        if raw.get(pos..pos + 2)? != b"\r\n" {
            return None;
        }
        pos += 2;
    }
}

fn parse_http_response(raw: &[u8]) -> std::io::Result<HttpResponse> {
    let sep = raw
        .windows(4)
        .position(|w| w == b"\r\n\r\n")
        .ok_or_else(|| std::io::Error::other("malformed HTTP response"))?;
    let head = std::str::from_utf8(&raw[..sep])
        .map_err(|_| std::io::Error::other("non-UTF-8 HTTP headers"))?;
    let mut lines = head.split("\r\n");
    let status_line = lines
        .next()
        .ok_or_else(|| std::io::Error::other("missing HTTP status line"))?;
    let status: u16 = status_line
        .split_whitespace()
        .nth(1)
        .and_then(|s| s.parse().ok())
        .ok_or_else(|| std::io::Error::other("invalid HTTP status code"))?;

    let mut chunked = false;
    let mut content_length: Option<usize> = None;
    for line in lines {
        if let Some((k, v)) = line.split_once(':') {
            if k.eq_ignore_ascii_case("transfer-encoding")
                && v.to_ascii_lowercase().contains("chunked")
            {
                chunked = true;
            } else if k.eq_ignore_ascii_case("content-length") {
                let parsed: usize = v
                    .trim()
                    .parse()
                    .map_err(|_| std::io::Error::other("invalid Content-Length header"))?;
                if let Some(prev) = content_length
                    && prev != parsed
                {
                    return Err(std::io::Error::other("conflicting Content-Length headers"));
                }
                content_length = Some(parsed);
            }
        }
    }

    let raw_body = &raw[sep + 4..];
    let body = if chunked {
        decode_chunked(raw_body)
            .ok_or_else(|| std::io::Error::other("invalid chunked HTTP body"))?
    } else if let Some(len) = content_length {
        if raw_body.len() < len {
            return Err(std::io::Error::other("truncated HTTP body"));
        }
        raw_body[..len].to_vec()
    } else {
        raw_body.to_vec()
    };

    Ok(HttpResponse { status, body })
}

fn http_request(
    addr: &str,
    method: &str,
    path: &str,
    sid: Option<&str>,
    json_body: Option<&str>,
    connect_timeout: Duration,
    io_timeout: Duration,
) -> std::io::Result<HttpResponse> {
    let sock: SocketAddr = addr
        .parse()
        .map_err(|err| std::io::Error::other(format!("invalid address {addr}: {err}")))?;
    let mut stream = TcpStream::connect_timeout(&sock, connect_timeout)?;
    stream.set_read_timeout(Some(io_timeout))?;
    stream.set_write_timeout(Some(io_timeout))?;

    let mut req = format!("{method} {path} HTTP/1.1\r\nHost: {addr}\r\nConnection: close\r\n");
    if let Some(token) = sid {
        if token.contains(['\r', '\n']) {
            return Err(std::io::Error::other("invalid session token characters"));
        }
        let _ = write!(req, "sid: {token}\r\n");
    }
    if let Some(body) = json_body {
        let _ = write!(
            req,
            "Content-Type: application/json\r\nContent-Length: {}\r\n\r\n{body}",
            body.len()
        );
    } else {
        req.push_str("\r\n");
    }

    stream.write_all(req.as_bytes())?;
    stream.flush()?;

    let mut raw = Vec::new();
    stream.take(MAX_HTTP_BYTES + 1).read_to_end(&mut raw)?;
    if raw.len() as u64 > MAX_HTTP_BYTES {
        return Err(std::io::Error::other("HTTP response exceeded size limit"));
    }
    parse_http_response(&raw)
}

fn http_ok(
    addr: &str,
    method: &str,
    path: &str,
    sid: Option<&str>,
    json_body: Option<&str>,
) -> std::io::Result<Vec<u8>> {
    let resp = http_request(
        addr,
        method,
        path,
        sid,
        json_body,
        Duration::from_secs(5),
        Duration::from_secs(15),
    )?;
    if (200..300).contains(&resp.status) {
        Ok(resp.body)
    } else {
        Err(std::io::Error::other(format!(
            "{method} {path} returned HTTP {}",
            resp.status
        )))
    }
}

fn extract_sid(body: &[u8]) -> Option<String> {
    let root = parse_json(body)?;
    let sid = root.get("session")?.get("sid")?.as_str()?;
    (!sid.is_empty()).then(|| sid.to_owned())
}

fn extract_list_addresses(body: &[u8]) -> Option<Vec<String>> {
    let root = parse_json(body)?;
    let lists = root.get("lists")?.as_array()?;
    let mut out = Vec::with_capacity(lists.len());
    for entry in lists {
        if let Some(addr) = entry.get("address").and_then(Json::as_str)
            && !addr.is_empty()
        {
            out.push(addr.to_owned());
        }
    }
    Some(out)
}

struct Session {
    sid: String,
}

impl Session {
    fn request(
        &self,
        method: &str,
        path: &str,
        json_body: Option<&str>,
    ) -> std::io::Result<Vec<u8>> {
        http_ok(PIHOLE_ADDR, method, path, Some(&self.sid), json_body)
    }
}

impl Drop for Session {
    fn drop(&mut self) {
        let _ = self.request("DELETE", "/api/auth", None);
    }
}

fn wait_ready() -> bool {
    let pw = Path::new(CLI_PW_PATH);
    for _ in 0..60 {
        let api_ok = http_request(
            PIHOLE_ADDR,
            "GET",
            "/api/auth",
            None,
            None,
            Duration::from_secs(2),
            Duration::from_secs(5),
        )
        .is_ok();
        let pw_ok = fs::metadata(pw).is_ok_and(|m| m.is_file() && m.len() > 0);
        if api_ok && pw_ok {
            return true;
        }
        thread::sleep(Duration::from_secs(1));
    }
    false
}

fn authenticate() -> std::io::Result<Session> {
    let raw_pw = fs::read_to_string(CLI_PW_PATH)?;
    let pw = raw_pw.trim_end_matches('\n');
    let payload = format!("{{\"password\":{}}}", encode_json_string(pw));
    let response = http_ok(PIHOLE_ADDR, "POST", "/api/auth", None, Some(&payload))?;
    let sid =
        extract_sid(&response).ok_or_else(|| std::io::Error::other("empty Pi-hole session id"))?;
    Ok(Session { sid })
}

fn reconcile() -> std::io::Result<()> {
    if !wait_ready() {
        return Err(std::io::Error::other(
            "Pi-hole API or cli_pw did not become ready in time",
        ));
    }

    let session = authenticate()?;
    let present_json = session.request("GET", "/api/lists?type=block", None)?;
    let present = extract_list_addresses(&present_json)
        .ok_or_else(|| std::io::Error::other("failed to parse Pi-hole lists response"))?;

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
        let path = format!("/api/lists/{encoded}?type=block");
        session.request("DELETE", &path, None)?;
        println!("removed {addr}");
        changed = true;
    }

    for addr in &to_add {
        let body = format!(
            "{{\"address\":{},\"type\":\"block\",\"enabled\":true,\"comment\":\"\"}}",
            encode_json_string(addr)
        );
        session.request("POST", "/api/lists?type=block", Some(&body))?;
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
        if !pid_out.status.success() {
            return Err(std::io::Error::other(format!(
                "systemctl show {FTL_UNIT} exited with {}",
                pid_out.status
            )));
        }
        if let Ok(pid) = String::from_utf8_lossy(&pid_out.stdout)
            .trim()
            .parse::<u32>()
            && pid > 0
        {
            let sig = Command::new(KILL_BIN)
                .args(["-s", "SIGRTMIN", &pid.to_string()])
                .status()?;
            if !sig.success() {
                return Err(std::io::Error::other(format!(
                    "failed to signal {FTL_UNIT} pid {pid}"
                )));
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
    use std::net::TcpListener;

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

    #[test]
    fn encodes_and_parses_pihole_json_payloads() {
        assert_eq!(
            encode_json_string("pw\"with\\slash\n"),
            "\"pw\\\"with\\\\slash\\n\""
        );
        let auth =
            br#"{"session":{"valid":true,"sid":"abc+/123=","validity":300},"took":9.29e-06}"#;
        assert_eq!(extract_sid(auth), Some("abc+/123=".to_owned()));
        assert_eq!(
            extract_sid(br#"{"session":{"valid":false,"sid":null}}"#),
            None
        );

        let lists = br#"{"lists":[{"id":1,"address":"file:///a.txt","enabled":true},{"id":2,"address":"https://b.test/list.txt","enabled":true}]}"#;
        assert_eq!(
            extract_list_addresses(lists),
            Some(vec![
                "file:///a.txt".to_owned(),
                "https://b.test/list.txt".to_owned(),
            ])
        );
    }

    #[test]
    fn parses_content_length_and_chunked_http_responses() {
        let plain = b"HTTP/1.1 200 OK\r\nContent-Length: 11\r\n\r\n{\"ok\":true}";
        let parsed = parse_http_response(plain).unwrap();
        assert_eq!(parsed.status, 200);
        assert_eq!(parsed.body, b"{\"ok\":true}");

        let chunked = b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhello\r\n6\r\n world\r\n0\r\n\r\n";
        let parsed_chunked = parse_http_response(chunked).unwrap();
        assert_eq!(parsed_chunked.status, 200);
        assert_eq!(parsed_chunked.body, b"hello world");

        assert!(parse_http_response(b"HTTP/1.1 200 OK\r\nContent-Length: nope\r\n\r\n").is_err());
        assert!(
            parse_http_response(
                b"HTTP/1.1 200 OK\r\nContent-Length: 1\r\nContent-Length: 2\r\n\r\nab"
            )
            .is_err()
        );
    }

    #[test]
    fn performs_http_request_against_loopback_server() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap().to_string();
        let server = thread::spawn(move || {
            let (mut stream, _) = listener.accept().unwrap();
            let mut buf = [0u8; 512];
            let n = stream.read(&mut buf).unwrap();
            let req = std::str::from_utf8(&buf[..n]).unwrap();
            assert!(req.starts_with("POST /api/auth HTTP/1.1\r\n"));
            assert!(req.contains("sid: tok1\r\n"));
            assert!(req.ends_with("{\"k\":\"v\"}"));
            let resp =
                b"HTTP/1.1 200 OK\r\nContent-Length: 24\r\n\r\n{\"session\":{\"sid\":\"ok\"}}";
            stream.write_all(resp).unwrap();
        });

        let body = http_ok(
            &addr,
            "POST",
            "/api/auth",
            Some("tok1"),
            Some("{\"k\":\"v\"}"),
        )
        .unwrap();
        assert_eq!(extract_sid(&body), Some("ok".to_owned()));
        server.join().unwrap();
    }
}
