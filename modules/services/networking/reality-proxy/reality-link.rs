#![forbid(unsafe_code)]
#![cfg_attr(harness, allow(dead_code, unused_imports))]

use std::env;
use std::fmt::Write as _;
use std::fs::{self, File};
use std::io::{BufRead, BufReader, Read, Write};
use std::net::{Shutdown, TcpListener, TcpStream};
use std::os::unix::fs::MetadataExt;
use std::path::Path;
use std::process::{self, Command, Stdio};
use std::thread;
use std::time::{Duration, Instant};

const IP_BIN: &str = match option_env!("IP_BIN") {
    Some(v) => v,
    None => "ip",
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

const WAIT_SECONDS: u64 = 300;
const MAX_HEADERS: usize = 64;
const MAX_LINE_BYTES: usize = 4096;
const MAX_JSON_DEPTH: usize = 64;
const IO_TIMEOUT: Duration = Duration::from_secs(10);
const POLL_INTERVAL: Duration = Duration::from_millis(50);

enum Json {
    Null,
    Bool(bool),
    Number(String),
    Str(String),
    Array(Vec<Json>),
    Object(Vec<(String, Json)>),
}

impl Json {
    fn get_mut(&mut self, key: &str) -> Option<&mut Json> {
        match self {
            Json::Object(entries) => entries.iter_mut().find(|(k, _)| k == key).map(|(_, v)| v),
            _ => None,
        }
    }

    fn set_string(&mut self, key: &str, value: String) -> bool {
        let Json::Object(entries) = self else {
            return false;
        };
        if let Some((_, slot)) = entries.iter_mut().find(|(k, _)| k == key) {
            *slot = Json::Str(value);
        } else {
            entries.push((key.to_owned(), Json::Str(value)));
        }
        true
    }

    fn index_mut(&mut self, idx: usize) -> Option<&mut Json> {
        match self {
            Json::Array(items) => items.get_mut(idx),
            _ => None,
        }
    }

    fn write_to(&self, out: &mut String) {
        match self {
            Json::Null => out.push_str("null"),
            Json::Bool(true) => out.push_str("true"),
            Json::Bool(false) => out.push_str("false"),
            Json::Number(raw) => out.push_str(raw),
            Json::Str(s) => write_json_string(s, out),
            Json::Array(items) => {
                out.push('[');
                for (idx, item) in items.iter().enumerate() {
                    if idx > 0 {
                        out.push(',');
                    }
                    item.write_to(out);
                }
                out.push(']');
            }
            Json::Object(entries) => {
                out.push('{');
                for (idx, (k, v)) in entries.iter().enumerate() {
                    if idx > 0 {
                        out.push(',');
                    }
                    write_json_string(k, out);
                    out.push(':');
                    v.write_to(out);
                }
                out.push('}');
            }
        }
    }
}

fn write_json_string(input: &str, out: &mut String) {
    out.push('"');
    for ch in input.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\u{0008}' => out.push_str("\\b"),
            '\u{000C}' => out.push_str("\\f"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => {
                let _ = write!(out, "\\u{:04x}", c as u32);
            }
            c => out.push(c),
        }
    }
    out.push('"');
}

struct Parser<'a> {
    src: &'a [u8],
    pos: usize,
}

impl<'a> Parser<'a> {
    fn new(src: &'a [u8]) -> Self {
        Self { src, pos: 0 }
    }

    fn skip_ws(&mut self) {
        while let Some(&b) = self.src.get(self.pos) {
            if matches!(b, b' ' | b'\t' | b'\n' | b'\r') {
                self.pos += 1;
            } else {
                break;
            }
        }
    }

    fn peek(&self) -> Option<u8> {
        self.src.get(self.pos).copied()
    }

    fn eat(&mut self, expected: &[u8]) -> bool {
        if self.src[self.pos..].starts_with(expected) {
            self.pos += expected.len();
            true
        } else {
            false
        }
    }

    fn parse_hex4(&mut self) -> Option<u16> {
        let hex = self.src.get(self.pos..self.pos + 4)?;
        self.pos += 4;
        u16::from_str_radix(std::str::from_utf8(hex).ok()?, 16).ok()
    }

    fn parse_string(&mut self) -> Option<String> {
        if self.peek()? != b'"' {
            return None;
        }
        self.pos += 1;
        let mut out = String::new();
        while let Some(&b) = self.src.get(self.pos) {
            self.pos += 1;
            match b {
                b'"' => return Some(out),
                b'\\' => {
                    let esc = *self.src.get(self.pos)?;
                    self.pos += 1;
                    match esc {
                        b'"' => out.push('"'),
                        b'\\' => out.push('\\'),
                        b'/' => out.push('/'),
                        b'b' => out.push('\u{0008}'),
                        b'f' => out.push('\u{000C}'),
                        b'n' => out.push('\n'),
                        b'r' => out.push('\r'),
                        b't' => out.push('\t'),
                        b'u' => {
                            let unit = self.parse_hex4()?;
                            if (0xD800..=0xDBFF).contains(&unit) {
                                if !self.eat(b"\\u") {
                                    return None;
                                }
                                let low = self.parse_hex4()?;
                                if !(0xDC00..=0xDFFF).contains(&low) {
                                    return None;
                                }
                                let cp = 0x10000
                                    + (((unit as u32 - 0xD800) << 10) | (low as u32 - 0xDC00));
                                out.push(char::from_u32(cp)?);
                            } else {
                                out.push(char::from_u32(unit as u32)?);
                            }
                        }
                        _ => return None,
                    }
                }
                c if c < 0x20 => return None,
                c if c < 0x80 => out.push(c as char),
                _ => {
                    let start = self.pos - 1;
                    while self.src.get(self.pos).is_some_and(|&x| (x & 0xC0) == 0x80) {
                        self.pos += 1;
                    }
                    let slice = std::str::from_utf8(&self.src[start..self.pos]).ok()?;
                    out.push_str(slice);
                }
            }
        }
        None
    }

    fn parse_number(&mut self) -> Option<String> {
        let start = self.pos;
        if self.peek() == Some(b'-') {
            self.pos += 1;
        }
        let digits_start = self.pos;
        while self.peek().is_some_and(|b| b.is_ascii_digit()) {
            self.pos += 1;
        }
        if self.pos == digits_start {
            return None;
        }
        if self.peek() == Some(b'.') {
            self.pos += 1;
            let frac_start = self.pos;
            while self.peek().is_some_and(|b| b.is_ascii_digit()) {
                self.pos += 1;
            }
            if self.pos == frac_start {
                return None;
            }
        }
        if matches!(self.peek(), Some(b'e' | b'E')) {
            self.pos += 1;
            if matches!(self.peek(), Some(b'+' | b'-')) {
                self.pos += 1;
            }
            let exp_start = self.pos;
            while self.peek().is_some_and(|b| b.is_ascii_digit()) {
                self.pos += 1;
            }
            if self.pos == exp_start {
                return None;
            }
        }
        std::str::from_utf8(&self.src[start..self.pos])
            .ok()
            .map(str::to_owned)
    }

    fn parse_value(&mut self, depth: usize) -> Option<Json> {
        if depth > MAX_JSON_DEPTH {
            return None;
        }
        self.skip_ws();
        match self.peek()? {
            b'n' => self.eat(b"null").then_some(Json::Null),
            b't' => self.eat(b"true").then_some(Json::Bool(true)),
            b'f' => self.eat(b"false").then_some(Json::Bool(false)),
            b'"' => self.parse_string().map(Json::Str),
            b'-' | b'0'..=b'9' => self.parse_number().map(Json::Number),
            b'[' => {
                self.pos += 1;
                let mut items = Vec::new();
                self.skip_ws();
                if self.peek() == Some(b']') {
                    self.pos += 1;
                    return Some(Json::Array(items));
                }
                loop {
                    items.push(self.parse_value(depth + 1)?);
                    self.skip_ws();
                    match self.peek()? {
                        b',' => self.pos += 1,
                        b']' => {
                            self.pos += 1;
                            return Some(Json::Array(items));
                        }
                        _ => return None,
                    }
                }
            }
            b'{' => {
                self.pos += 1;
                let mut entries = Vec::new();
                self.skip_ws();
                if self.peek() == Some(b'}') {
                    self.pos += 1;
                    return Some(Json::Object(entries));
                }
                loop {
                    self.skip_ws();
                    let key = self.parse_string()?;
                    self.skip_ws();
                    if self.peek()? != b':' {
                        return None;
                    }
                    self.pos += 1;
                    let val = self.parse_value(depth + 1)?;
                    entries.push((key, val));
                    self.skip_ws();
                    match self.peek()? {
                        b',' => self.pos += 1,
                        b'}' => {
                            self.pos += 1;
                            return Some(Json::Object(entries));
                        }
                        _ => return None,
                    }
                }
            }
            _ => None,
        }
    }
}

fn parse_json(src: &[u8]) -> Option<Json> {
    let mut parser = Parser::new(src);
    let value = parser.parse_value(0)?;
    parser.skip_ws();
    (parser.pos == src.len()).then_some(value)
}

#[derive(Debug)]
enum RenderError {
    InvalidProfiles,
    UnknownClient(Vec<String>),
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

    let known: Vec<String> = entries.iter().map(|(k, _)| k.clone()).collect();
    let Some((_, mut profile)) = entries.into_iter().find(|(k, _)| k == name) else {
        return Err(RenderError::UnknownClient(known));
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
            let _ = write!(out, "%{byte:02X}");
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
        let _ = write!(out, "{b:02x}");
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

#[cfg(harness)]
fn run_harness() -> Result<(), String> {
    let args: Vec<String> = env::args().collect();
    if args.len() != 7 || args[1] != "render" {
        return Err(
            "usage: reality-link-render render <profiles> <name> <uuid_file> <public_key_file> <short_id_file>"
                .to_owned(),
        );
    }
    let profiles = fs::read(&args[2]).map_err(|e| format!("failed to read profiles: {e}"))?;
    let uuid = fs::read_to_string(&args[4]).map_err(|e| format!("failed to read uuid: {e}"))?;
    let pubkey =
        fs::read_to_string(&args[5]).map_err(|e| format!("failed to read public_key: {e}"))?;
    let short_id =
        fs::read_to_string(&args[6]).map_err(|e| format!("failed to read short_id: {e}"))?;

    match render_client_profile(&profiles, &args[3], &uuid, &pubkey, &short_id) {
        Ok(rendered) => {
            print!("{rendered}");
            Ok(())
        }
        Err(RenderError::InvalidProfiles) => Err("invalid profiles JSON".to_owned()),
        Err(RenderError::UnknownClient(_)) => Err(format!("unknown client {}", args[3])),
        Err(RenderError::MalformedProfile) => Err("malformed client profile".to_owned()),
    }
}

#[cfg(not(harness))]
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

    let profiles_bytes =
        fs::read(PROFILES_PATH).map_err(|err| format!("failed to read {PROFILES_PATH}: {err}"))?;

    let dir = Path::new(SECRET_DIR);
    let user_uuid_path = dir.join("users").join(&name);
    let uuid = fs::read_to_string(&user_uuid_path).unwrap_or_default();
    let public_key = fs::read_to_string(dir.join("public_key")).unwrap_or_default();
    let short_id = fs::read_to_string(dir.join("short_id")).unwrap_or_default();

    let rendered =
        match render_client_profile(&profiles_bytes, &name, &uuid, &public_key, &short_id) {
            Ok(json) => json,
            Err(RenderError::UnknownClient(known)) => {
                eprintln!("{name} is not in modules.services.realityProxy.users. Known clients:");
                for client in known {
                    println!("{client}");
                }
                return Err(String::new());
            }
            Err(RenderError::InvalidProfiles | RenderError::MalformedProfile) => {
                return Err("failed to render client profile".to_owned());
            }
        };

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

    let route_out = Command::new(IP_BIN)
        .args(["route", "get", "192.0.2.1"])
        .output()
        .map_err(|err| format!("ip route failed: {err}"))?;
    let lan = parse_route_src(&String::from_utf8_lossy(&route_out.stdout))
        .ok_or_else(|| "no IPv4 route, connect to the network the device is on".to_owned())?;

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
        rendered.as_bytes(),
        Duration::from_secs(WAIT_SECONDS),
    ) {
        println!("profile fetched, closing port {port}");
        Ok(())
    } else {
        Err(format!("nothing fetched the profile, closing port {port}"))
    }
}

fn main() {
    #[cfg(harness)]
    let result = run_harness();
    #[cfg(not(harness))]
    let result = run();

    if let Err(err) = result {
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
        match err {
            Some(RenderError::UnknownClient(known)) => assert_eq!(known, vec!["Phone"]),
            _ => panic!("expected UnknownClient"),
        }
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
