#![forbid(unsafe_code)]

use std::env;
use std::fs::{self, File};
use std::io::{BufRead, BufReader, Read, Write};
use std::net::{Shutdown, TcpListener, TcpStream};
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::process::{self, Command, Stdio};
use std::thread;
use std::time::{Duration, Instant};

const IP_BIN: &str = match option_env!("IP_BIN") {
    Some(v) => v,
    None => "ip",
};

const JQ_BIN: &str = match option_env!("JQ_BIN") {
    Some(v) => v,
    None => "jq",
};

const NFT_BIN: &str = match option_env!("NFT_BIN") {
    Some(v) => v,
    None => "nft",
};

const QRENCODE_BIN: &str = match option_env!("QRENCODE_BIN") {
    Some(v) => v,
    None => "qrencode",
};

const SECRET_DIR: &str = match option_env!("REALITY_SECRET_DIR") {
    Some(v) => v,
    None => "/var/lib/sing-box/reality",
};

const PROFILES_PATH: &str = match option_env!("REALITY_PROFILES") {
    Some(v) => v,
    None => "",
};

const FILL_JQ_PATH: &str = match option_env!("REALITY_FILL_JQ") {
    Some(v) => v,
    None => "",
};

const WAIT_SECONDS: u64 = 300;
const MAX_HEADERS: usize = 64;
const MAX_LINE_BYTES: usize = 4096;
const IO_TIMEOUT: Duration = Duration::from_secs(10);
const POLL_INTERVAL: Duration = Duration::from_millis(50);

fn ct_eq(a: &[u8], b: &[u8]) -> bool {
    if a.len() != b.len() {
        return false;
    }
    let mut diff = 0u8;
    for (&x, &y) in a.iter().zip(b.iter()) {
        diff |= x ^ y;
    }
    diff == 0
}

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

fn parse_route_src(output: &str) -> Option<String> {
    let mut tokens = output.split_whitespace();
    while let Some(tok) = tokens.next() {
        if tok == "src" {
            return tokens.next().map(str::to_owned);
        }
    }
    None
}

fn parse_nft_handle(output: &str) -> Option<String> {
    for line in output.lines() {
        if let Some((_, tail)) = line.rsplit_once("# handle ") {
            let trimmed = tail.trim();
            if !trimmed.is_empty() && trimmed.bytes().all(|b| b.is_ascii_digit()) {
                return Some(trimmed.to_owned());
            }
        }
    }
    None
}

fn read_random_bytes<const N: usize>() -> std::io::Result<[u8; N]> {
    let mut buf = [0u8; N];
    File::open("/dev/urandom")?.read_exact(&mut buf)?;
    Ok(buf)
}

fn hex_encode(bytes: &[u8]) -> String {
    let mut out = String::with_capacity(bytes.len() * 2);
    for &b in bytes {
        out.push_str(&format!("{b:02x}"));
    }
    out
}

fn bind_ephemeral(lan: &str) -> std::io::Result<(TcpListener, u16)> {
    for _ in 0..32 {
        let raw = read_random_bytes::<2>()?;
        let port = 45000 + (u16::from_ne_bytes(raw) % 15000);
        if let Ok(listener) = TcpListener::bind(format!("{lan}:{port}")) {
            return Ok((listener, port));
        }
    }
    Err(std::io::Error::other(format!(
        "failed to bind ephemeral port on {lan}"
    )))
}

struct NftRuleGuard {
    handle: String,
}

impl Drop for NftRuleGuard {
    fn drop(&mut self) {
        let _ = Command::new(NFT_BIN)
            .args([
                "delete",
                "rule",
                "inet",
                "nixos-fw",
                "input-allow",
                "handle",
                &self.handle,
            ])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
    }
}

fn read_bounded_line<R: BufRead>(reader: &mut R, buf: &mut Vec<u8>) -> Option<usize> {
    buf.clear();
    let mut limited = reader.take((MAX_LINE_BYTES + 1) as u64);
    let n = limited.read_until(b'\n', buf).ok()?;
    if n == 0 || buf.len() > MAX_LINE_BYTES {
        return None;
    }
    Some(n)
}

fn handle_client(mut stream: TcpStream, expected_path: &str, body: &[u8]) -> bool {
    let _ = stream.set_nonblocking(false);
    let _ = stream.set_read_timeout(Some(IO_TIMEOUT));
    let _ = stream.set_write_timeout(Some(IO_TIMEOUT));

    let Ok(clone) = stream.try_clone() else {
        return false;
    };
    let mut reader = BufReader::new(clone);
    let mut line_buf = Vec::with_capacity(256);

    if read_bounded_line(&mut reader, &mut line_buf).is_none() {
        return false;
    }

    let authorized = {
        let Ok(request_line) = std::str::from_utf8(&line_buf) else {
            return false;
        };
        let mut parts = request_line
            .trim_end_matches(['\r', '\n'])
            .split_whitespace();
        let method = parts.next().unwrap_or("");
        let path = parts.next().unwrap_or("");
        method == "GET" && ct_eq(path.as_bytes(), expected_path.as_bytes())
    };

    let mut header_count = 0usize;
    loop {
        if read_bounded_line(&mut reader, &mut line_buf).is_none() {
            return false;
        }
        let Ok(line) = std::str::from_utf8(&line_buf) else {
            return false;
        };
        if line.trim_end_matches(['\r', '\n']).is_empty() {
            break;
        }
        header_count += 1;
        if header_count > MAX_HEADERS {
            return false;
        }
    }

    if authorized {
        let header = format!(
            "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
            body.len()
        );
        if stream.write_all(header.as_bytes()).is_ok()
            && stream.write_all(body).is_ok()
            && stream.flush().is_ok()
        {
            let _ = stream.shutdown(Shutdown::Both);
            return true;
        }
        return false;
    }

    let _ = stream
        .write_all(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
    let _ = stream.flush();
    let _ = stream.shutdown(Shutdown::Both);
    false
}

fn serve_once(listener: &TcpListener, token: &str, body: &[u8], timeout: Duration) -> bool {
    if listener.set_nonblocking(true).is_err() {
        return false;
    }
    let expected_path = format!("/{token}");
    let deadline = Instant::now() + timeout;

    while Instant::now() < deadline {
        match listener.accept() {
            Ok((stream, _)) => {
                if handle_client(stream, &expected_path, body) {
                    return true;
                }
            }
            Err(err) if err.kind() == std::io::ErrorKind::WouldBlock => {
                thread::sleep(POLL_INTERVAL);
            }
            Err(_) => return false,
        }
    }
    false
}

fn run() -> Result<(), String> {
    let usage = "usage: sudo reality-link \"<name from modules.services.realityProxy.users>\"";
    let name = env::args()
        .nth(1)
        .filter(|s| !s.is_empty())
        .ok_or_else(|| usage.to_owned())?;

    let is_root = fs::metadata("/proc/self").is_ok_and(|meta| meta.uid() == 0);
    if !is_root {
        return Err(format!(
            "reality-link reads the client secrets in {SECRET_DIR}, run it with sudo"
        ));
    }

    let has_client = Command::new(JQ_BIN)
        .args(["-e", "--arg", "name", &name, "has($name)", PROFILES_PATH])
        .stdout(Stdio::null())
        .status()
        .is_ok_and(|s| s.success());
    if !has_client {
        eprintln!("{name} is not in modules.services.realityProxy.users. Known clients:");
        let _ = Command::new(JQ_BIN)
            .args(["-r", "keys[]", PROFILES_PATH])
            .stdout(Stdio::inherit())
            .status();
        return Err(String::new());
    }

    let dir = Path::new(SECRET_DIR);
    let user_uuid = dir.join("users").join(&name);
    if !fs::metadata(&user_uuid).is_ok_and(|m| m.is_file() && m.len() > 0) {
        return Err(format!(
            "{} is missing. Activate the configuration that added {name}",
            user_uuid.display()
        ));
    }

    let route_out = Command::new(IP_BIN)
        .args(["route", "get", "192.0.2.1"])
        .output()
        .map_err(|err| format!("ip route failed: {err}"))?;
    let lan = parse_route_src(&String::from_utf8_lossy(&route_out.stdout))
        .ok_or_else(|| "no IPv4 route, connect to the network the device is on".to_owned())?;

    let public_key = dir.join("public_key");
    let short_id = dir.join("short_id");
    let profile_out = Command::new(JQ_BIN)
        .args([
            "--arg",
            "name",
            &name,
            "--rawfile",
            "uuid",
            &user_uuid.to_string_lossy(),
            "--rawfile",
            "public_key",
            &public_key.to_string_lossy(),
            "--rawfile",
            "short_id",
            &short_id.to_string_lossy(),
            "-f",
            FILL_JQ_PATH,
            PROFILES_PATH,
        ])
        .output()
        .map_err(|err| format!("failed to render profile: {err}"))?;
    if !profile_out.status.success() || profile_out.stdout.is_empty() {
        return Err("failed to render client profile".to_owned());
    }

    let token = hex_encode(
        &read_random_bytes::<16>().map_err(|err| format!("failed to read /dev/urandom: {err}"))?,
    );
    let (listener, port) =
        bind_ephemeral(&lan).map_err(|err| format!("failed to listen on {lan}: {err}"))?;

    let nft_out = Command::new(NFT_BIN)
        .args([
            "--echo",
            "--handle",
            "insert",
            "rule",
            "inet",
            "nixos-fw",
            "input-allow",
            "ip",
            "daddr",
            &lan,
            "tcp",
            "dport",
            &port.to_string(),
            "accept",
        ])
        .output()
        .map_err(|err| format!("failed to run nft: {err}"))?;
    let handle = parse_nft_handle(&String::from_utf8_lossy(&nft_out.stdout))
        .ok_or_else(|| format!("failed to open temporary firewall rule on {lan}:{port}"))?;
    let _guard = NftRuleGuard { handle };

    let url = format!("http://{lan}:{port}/{token}");
    let import_uri = format!(
        "sing-box://import-remote-profile?url={}#{}",
        url_encode(&url),
        url_encode(&name)
    );
    let mut qr = Command::new(QRENCODE_BIN)
        .args(["-t", "ansiutf8"])
        .stdin(Stdio::piped())
        .spawn()
        .map_err(|err| format!("qrencode failed: {err}"))?;
    if let Some(mut stdin) = qr.stdin.take() {
        let _ = stdin.write_all(import_uri.as_bytes());
        let _ = stdin.write_all(b"\n");
    }
    let _ = qr.wait();

    println!("Scan the code in the sing-box app and turn Auto Update off before Create");
    println!(
        "The profile is served on {lan}:{port} for {WAIT_SECONDS} seconds or until the device fetches it"
    );

    if serve_once(
        &listener,
        &token,
        &profile_out.stdout,
        Duration::from_secs(WAIT_SECONDS),
    ) {
        println!("profile fetched, closing port {port}");
        Ok(())
    } else {
        Err(format!("nothing fetched the profile, closing port {port}"))
    }
}

fn main() {
    let _ = PathBuf::new();
    if let Err(err) = run() {
        if !err.is_empty() {
            eprintln!("{err}");
        }
        process::exit(1);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn send_request(addr: std::net::SocketAddr, request: &str) -> String {
        let mut stream = TcpStream::connect(addr).unwrap();
        stream.write_all(request.as_bytes()).unwrap();
        let mut response = String::new();
        stream.read_to_string(&mut response).unwrap();
        response
    }

    #[test]
    fn parses_route_src_nft_handle_and_url_encoding() {
        assert_eq!(
            parse_route_src("192.0.2.1 via 192.168.1.1 dev wlp0s20f3 src 192.168.1.50 uid 0"),
            Some("192.168.1.50".to_owned())
        );
        assert_eq!(
            parse_nft_handle("insert rule inet nixos-fw input-allow ip daddr 192.168.1.50 tcp dport 50000 accept # handle 42\n"),
            Some("42".to_owned())
        );
        assert_eq!(url_encode("Arda iPhone 13"), "Arda%20iPhone%2013");
    }

    #[test]
    fn serve_once_returns_404_on_wrong_token_and_200_on_match() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let body = b"{\"ok\":true}".to_vec();

        let server = thread::spawn(move || {
            serve_once(&listener, "secret123", &body, Duration::from_secs(5))
        });

        let miss = send_request(addr, "GET /wrong HTTP/1.1\r\nHost: localhost\r\n\r\n");
        assert!(miss.starts_with("HTTP/1.1 404 Not Found\r\n"));

        let hit = send_request(addr, "GET /secret123 HTTP/1.1\r\nHost: localhost\r\n\r\n");
        assert!(hit.starts_with("HTTP/1.1 200 OK\r\n"));
        assert!(hit.ends_with("\r\n\r\n{\"ok\":true}"));

        assert!(server.join().unwrap());
    }

    #[test]
    fn serve_once_rejects_excessive_headers_and_still_serves_valid_client() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let body = b"{}".to_vec();

        let server =
            thread::spawn(move || serve_once(&listener, "tok", &body, Duration::from_secs(5)));

        let mut flood = String::from("GET /tok HTTP/1.1\r\n");
        for i in 0..70 {
            flood.push_str(&format!("X-H-{i}: v\r\n"));
        }
        flood.push_str("\r\n");
        let rejected = send_request(addr, &flood);
        assert!(rejected.is_empty());

        let hit = send_request(addr, "GET /tok HTTP/1.1\r\nHost: localhost\r\n\r\n");
        assert!(hit.starts_with("HTTP/1.1 200 OK\r\n"));
        assert!(server.join().unwrap());
    }
}
