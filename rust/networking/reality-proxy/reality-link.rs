#![forbid(unsafe_code)]

use nixos_json::{Json, parse as parse_json};
use std::process;

#[derive(Debug)]
enum RenderError {
    InvalidProfiles,
    UnknownClient,
    MalformedProfile,
}

fn render_client_profile(
    profiles_json: &[u8],
    name: &str,
    uuid: &str,
    public_key: &str,
    short_id: &str,
) -> Result<String, RenderError> {
    let Some(Json::Object(entries)) = parse_json(profiles_json) else {
        return Err(RenderError::InvalidProfiles);
    };

    let Some((_, mut profile)) = entries.into_iter().find(|(k, _)| k == name) else {
        return Err(RenderError::UnknownClient);
    };

    let outbound = profile
        .get_mut("outbounds")
        .and_then(|arr| arr.index_mut(0))
        .ok_or(RenderError::MalformedProfile)?;

    if !outbound.set_string("uuid", uuid.trim_end_matches('\n').to_owned()) {
        return Err(RenderError::MalformedProfile);
    }

    let reality = outbound
        .get_mut("tls")
        .and_then(|tls| tls.get_mut("reality"))
        .ok_or(RenderError::MalformedProfile)?;

    if !reality.set_string("public_key", public_key.trim_end_matches('\n').to_owned())
        || !reality.set_string("short_id", short_id.trim_end_matches('\n').to_owned())
    {
        return Err(RenderError::MalformedProfile);
    }

    let mut rendered = String::with_capacity(profiles_json.len());
    profile.write_to(&mut rendered);
    rendered.push('\n');
    Ok(rendered)
}

#[cfg(harness)]
fn run_harness() -> Result<(), String> {
    let args: Vec<String> = std::env::args().collect();
    if args.len() != 7 || args[1] != "render" {
        return Err(
            "usage: reality-link-render render <profiles> <name> <uuid_file> <public_key_file> <short_id_file>"
                .to_owned(),
        );
    }
    let profiles = std::fs::read(&args[2]).map_err(|e| format!("failed to read profiles: {e}"))?;
    let uuid =
        std::fs::read_to_string(&args[4]).map_err(|e| format!("failed to read uuid: {e}"))?;
    let pubkey =
        std::fs::read_to_string(&args[5]).map_err(|e| format!("failed to read public_key: {e}"))?;
    let short_id =
        std::fs::read_to_string(&args[6]).map_err(|e| format!("failed to read short_id: {e}"))?;

    match render_client_profile(&profiles, &args[3], &uuid, &pubkey, &short_id) {
        Ok(rendered) => {
            print!("{rendered}");
            Ok(())
        }
        Err(RenderError::InvalidProfiles) => Err("invalid profiles JSON".to_owned()),
        Err(RenderError::UnknownClient) => Err(format!("unknown client {}", args[3])),
        Err(RenderError::MalformedProfile) => Err("malformed client profile".to_owned()),
    }
}

#[cfg(not(harness))]
mod runtime {
    use super::{Json, RenderError, parse_json, render_client_profile};
    use std::env;
    use std::fmt::Write as _;
    use std::fs::{self, File};
    use std::io::{BufRead, BufReader, Read, Write};
    use std::net::{IpAddr, Shutdown, TcpListener, TcpStream, UdpSocket};
    use std::os::unix::fs::MetadataExt;
    use std::path::Path;
    use std::process::{Command, Stdio};
    use std::thread;
    use std::time::{Duration, Instant};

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

    const WAIT_SECONDS: u64 = 300;
    const MAX_HEADERS: usize = 64;
    const MAX_LINE_BYTES: usize = 4096;
    const IO_TIMEOUT: Duration = Duration::from_secs(10);
    const POLL_INTERVAL: Duration = Duration::from_millis(50);

    pub fn is_valid_client_name(name: &str) -> bool {
        !name.is_empty() && name != "." && name != ".." && !name.contains(['/', '\\', '\0'])
    }

    fn known_clients(profiles_json: &[u8]) -> Result<Vec<String>, RenderError> {
        let Some(Json::Object(entries)) = parse_json(profiles_json) else {
            return Err(RenderError::InvalidProfiles);
        };
        Ok(entries.into_iter().map(|(k, _)| k).collect())
    }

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

    pub fn url_encode(input: &str) -> String {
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

    fn detect_lan_ipv4() -> Option<String> {
        let sock = UdpSocket::bind("0.0.0.0:0").ok()?;
        sock.connect("192.0.2.1:80").ok()?;
        match sock.local_addr().ok()?.ip() {
            IpAddr::V4(ip) if !ip.is_loopback() && !ip.is_unspecified() => Some(ip.to_string()),
            _ => None,
        }
    }

    pub fn parse_nft_handle(output: &str) -> Option<String> {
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
            let _ = write!(out, "{b:02x}");
        }
        out
    }

    fn bind_ephemeral(lan: &str) -> std::io::Result<(TcpListener, u16)> {
        for _ in 0..32 {
            let raw = read_random_bytes::<2>()?;
            let port = 45_000 + (u16::from_ne_bytes(raw) % 15_000);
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
        if n == 0 || buf.len() > MAX_LINE_BYTES || !buf.ends_with(b"\n") {
            return None;
        }
        Some(n)
    }

    fn apply_remaining_timeout(stream: &TcpStream, deadline: Instant) -> bool {
        let Some(remaining) = deadline.checked_duration_since(Instant::now()) else {
            return false;
        };
        if remaining.is_zero() {
            return false;
        }
        stream.set_read_timeout(Some(remaining)).is_ok()
    }

    fn handle_client(
        mut stream: TcpStream,
        expected_path: &str,
        body: &[u8],
        overall_deadline: Instant,
    ) -> bool {
        let _ = stream.set_nonblocking(false);
        let conn_deadline = (Instant::now() + IO_TIMEOUT).min(overall_deadline);
        let _ = stream.set_write_timeout(Some(IO_TIMEOUT));
        if !apply_remaining_timeout(&stream, conn_deadline) {
            return false;
        }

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
            if !apply_remaining_timeout(&stream, conn_deadline) {
                return false;
            }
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

    pub fn serve_once(listener: &TcpListener, token: &str, body: &[u8], timeout: Duration) -> bool {
        if listener.set_nonblocking(true).is_err() {
            return false;
        }
        let expected_path = format!("/{token}");
        let deadline = Instant::now() + timeout;

        while Instant::now() < deadline {
            match listener.accept() {
                Ok((stream, _)) => {
                    if handle_client(stream, &expected_path, body, deadline) {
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

    pub fn run() -> Result<(), String> {
        let usage = "usage: sudo reality-link \"<name from modules.services.realityProxy.users>\"";
        let name = env::args()
            .nth(1)
            .filter(|s| !s.is_empty())
            .ok_or_else(|| usage.to_owned())?;
        if !is_valid_client_name(&name) {
            return Err(format!("invalid client name: {name}"));
        }

        let is_root = fs::metadata("/proc/self").is_ok_and(|meta| meta.uid() == 0);
        if !is_root {
            return Err(format!(
                "reality-link reads the client secrets in {SECRET_DIR}, run it with sudo"
            ));
        }

        let profiles_bytes = fs::read(PROFILES_PATH)
            .map_err(|err| format!("failed to read {PROFILES_PATH}: {err}"))?;
        let known = known_clients(&profiles_bytes)
            .map_err(|_| "failed to parse client profiles".to_owned())?;
        if !known.iter().any(|client| client == &name) {
            eprintln!("{name} is not in modules.services.realityProxy.users. Known clients:");
            for client in known {
                println!("{client}");
            }
            return Err(String::new());
        }

        let dir = Path::new(SECRET_DIR);
        let user_uuid_path = dir.join("users").join(&name);
        let uuid = fs::read_to_string(&user_uuid_path).unwrap_or_default();
        let public_key = fs::read_to_string(dir.join("public_key")).unwrap_or_default();
        let short_id = fs::read_to_string(dir.join("short_id")).unwrap_or_default();

        if uuid.trim().is_empty() {
            return Err(format!(
                "{} is missing. Activate the configuration that added {name}",
                user_uuid_path.display()
            ));
        }
        if public_key.trim().is_empty() || short_id.trim().is_empty() {
            return Err(format!(
                "Reality keys in {SECRET_DIR} are missing. Activate the configuration first"
            ));
        }

        let rendered = render_client_profile(&profiles_bytes, &name, &uuid, &public_key, &short_id)
            .map_err(|_| "failed to render client profile".to_owned())?;

        let lan = detect_lan_ipv4()
            .ok_or_else(|| "no IPv4 route, connect to the network the device is on".to_owned())?;

        let token = hex_encode(
            &read_random_bytes::<16>()
                .map_err(|err| format!("failed to read /dev/urandom: {err}"))?,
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
        if !nft_out.status.success() {
            let stderr = String::from_utf8_lossy(&nft_out.stderr);
            return Err(format!(
                "nft exited with {} opening {lan}:{port}: {}",
                nft_out.status,
                stderr.trim()
            ));
        }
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
        match qr.wait() {
            Ok(status) if status.success() => {}
            Ok(status) => eprintln!("qrencode exited with {status}"),
            Err(err) => eprintln!("qrencode wait failed: {err}"),
        }

        println!("Scan the code in the sing-box app and turn Auto Update off before Create");
        println!(
            "The profile is served on {lan}:{port} for {WAIT_SECONDS} seconds or until the device fetches it"
        );

        if serve_once(
            &listener,
            &token,
            rendered.as_bytes(),
            Duration::from_secs(WAIT_SECONDS),
        ) {
            println!("profile fetched, closing port {port}");
            Ok(())
        } else {
            Err(format!("nothing fetched the profile, closing port {port}"))
        }
    }
}

fn main() {
    #[cfg(harness)]
    let result = run_harness();
    #[cfg(not(harness))]
    let result = runtime::run();

    if let Err(err) = result {
        if !err.is_empty() {
            eprintln!("{err}");
        }
        process::exit(1);
    }
}

#[cfg(test)]
mod tests {
    use super::runtime::{is_valid_client_name, parse_nft_handle, serve_once, url_encode};
    use super::*;
    use std::io::{Read, Write};
    use std::net::{TcpListener, TcpStream};
    use std::thread;
    use std::time::Duration;

    fn send_request(addr: std::net::SocketAddr, request: &str) -> String {
        let mut stream = TcpStream::connect(addr).unwrap();
        stream.write_all(request.as_bytes()).unwrap();
        let mut response = String::new();
        stream.read_to_string(&mut response).unwrap();
        response
    }

    #[test]
    fn renders_client_profile_and_rejects_unknown_clients() {
        let profiles = br#"{
            "Phone": {
                "outbounds": [
                    {
                        "type": "vless",
                        "uuid": "",
                        "tls": {
                            "enabled": true,
                            "reality": {
                                "enabled": true,
                                "public_key": "",
                                "short_id": ""
                            }
                        }
                    },
                    {"type": "direct"}
                ]
            }
        }"#;
        let rendered =
            render_client_profile(profiles, "Phone", "u-1\n", "pk-2\n", "sid-3\n").unwrap();
        let parsed = parse_json(rendered.as_bytes()).unwrap();
        let mut roundtrip = String::new();
        parsed.write_to(&mut roundtrip);
        assert!(roundtrip.contains("\"uuid\":\"u-1\""));
        assert!(roundtrip.contains("\"public_key\":\"pk-2\""));
        assert!(roundtrip.contains("\"short_id\":\"sid-3\""));

        let err = render_client_profile(profiles, "Missing", "u", "p", "s").err();
        assert!(matches!(err, Some(RenderError::UnknownClient)));
    }

    #[test]
    fn parses_nft_handle_and_url_encoding() {
        assert_eq!(
            parse_nft_handle(
                "insert rule inet nixos-fw input-allow ip daddr 192.168.1.50 tcp dport 50000 accept # handle 42\n"
            ),
            Some("42".to_owned())
        );
        assert_eq!(url_encode("Arda iPhone 13"), "Arda%20iPhone%2013");
        assert!(is_valid_client_name("Arda iPhone 13"));
        for bad in ["", ".", "..", "../private_key", "a/b", "a\\b", "a\0b"] {
            assert!(!is_valid_client_name(bad));
        }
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
