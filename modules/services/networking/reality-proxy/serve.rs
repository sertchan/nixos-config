#![forbid(unsafe_code)]

use std::env;
use std::io::{BufRead, BufReader, Read, Write};
use std::net::{Shutdown, TcpListener, TcpStream};
use std::process;
use std::thread;
use std::time::{Duration, Instant};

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

    let clone = match stream.try_clone() {
        Ok(s) => s,
        Err(_) => return false,
    };
    let mut reader = BufReader::new(clone);
    let mut line_buf = Vec::with_capacity(256);

    if read_bounded_line(&mut reader, &mut line_buf).is_none() {
        return false;
    }
    let authorized = {
        let request_line = match std::str::from_utf8(&line_buf) {
            Ok(s) => s.trim_end_matches(['\r', '\n']),
            Err(_) => return false,
        };
        let mut parts = request_line.split_whitespace();
        let method = parts.next().unwrap_or("");
        let path = parts.next().unwrap_or("");
        method == "GET" && ct_eq(path.as_bytes(), expected_path.as_bytes())
    };

    let mut header_count = 0usize;
    loop {
        if read_bounded_line(&mut reader, &mut line_buf).is_none() {
            return false;
        }
        let trimmed = match std::str::from_utf8(&line_buf) {
            Ok(s) => s.trim_end_matches(['\r', '\n']),
            Err(_) => return false,
        };
        if trimmed.is_empty() {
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

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() != 4 {
        eprintln!("usage: reality-profile-serve <bind:port> <token> <timeout_secs>");
        process::exit(2);
    }

    let bind_addr = &args[1];
    let token = &args[2];
    let timeout_secs: u64 = match args[3].parse() {
        Ok(secs) if secs > 0 => secs,
        _ => {
            eprintln!("invalid timeout");
            process::exit(2);
        }
    };

    let mut body = Vec::new();
    if std::io::stdin().read_to_end(&mut body).is_err() || body.is_empty() {
        eprintln!("empty profile on stdin");
        process::exit(1);
    }

    let listener = match TcpListener::bind(bind_addr) {
        Ok(listener) => listener,
        Err(err) => {
            eprintln!("failed to listen on {bind_addr}: {err}");
            process::exit(1);
        }
    };

    if serve_once(&listener, token, &body, Duration::from_secs(timeout_secs)) {
        process::exit(0);
    }
    process::exit(1);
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
