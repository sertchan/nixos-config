#![forbid(unsafe_code)]

use nixos_json::{Json, parse as parse_json};
use std::env;
use std::fs;
use std::path::Path;
use std::process::{Command, ExitCode};

const SING_BOX_BIN: &str = match option_env!("SING_BOX_BIN") {
    Some(v) => v,
    None => "sing-box",
};

const RENDER_BIN: &str = match option_env!("RENDER_BIN") {
    Some(v) => v,
    None => "reality-link-render",
};

const HOSTNAME_PORT: &str = "80";
const LOOPBACK: &str = "127.0.0.1";

fn parse_keypair(output: &str) -> Result<(&str, &str), String> {
    let mut private_key = None;
    let mut public_key = None;
    for line in output.lines() {
        if let Some(val) = line.strip_prefix("PrivateKey: ") {
            private_key = Some(val.trim());
        } else if let Some(val) = line.strip_prefix("PublicKey: ") {
            public_key = Some(val.trim());
        }
    }
    let Some(priv_k) = private_key.filter(|s| !s.is_empty()) else {
        return Err("sing-box keypair output missing PrivateKey".to_owned());
    };
    let Some(pub_k) = public_key.filter(|s| !s.is_empty()) else {
        return Err("sing-box keypair output missing PublicKey".to_owned());
    };
    Ok((priv_k, pub_k))
}

fn replace_secrets(value: &mut Json) -> Result<(), String> {
    match value {
        Json::Array(items) => {
            for item in items {
                replace_secrets(item)?;
            }
            Ok(())
        }
        Json::Object(entries) => {
            if entries.len() == 1
                && entries[0].0 == "_secret"
                && let Json::Str(path) = &entries[0].1
            {
                let secret = fs::read_to_string(path)
                    .map_err(|err| format!("failed to read secret {path}: {err}"))?;
                *value = Json::Str(secret.trim_end_matches('\n').to_owned());
                return Ok(());
            }
            for (_, v) in entries {
                replace_secrets(v)?;
            }
            Ok(())
        }
        Json::Null | Json::Bool(_) | Json::Number(_) | Json::Str(_) => Ok(()),
    }
}

fn is_restricted_route(rule: &Json) -> bool {
    rule.get("auth_user").is_some() && rule.get("action").and_then(Json::as_str) == Some("route")
}

fn string_array(values: &[&str]) -> Json {
    Json::Array(
        values
            .iter()
            .map(|value| Json::Str((*value).to_owned()))
            .collect(),
    )
}

fn build_expected_restricted(forwards: &Json, clients: &Json) -> Result<Vec<Json>, String> {
    let Some(forward_entries) = forwards.as_object() else {
        return Err("forwards spec must be a JSON object".to_owned());
    };
    let Some(client_entries) = clients.as_object() else {
        return Err("clients permissions must be a JSON object".to_owned());
    };

    let mut expected = Vec::new();
    for (name, fwd) in forward_entries {
        if fwd.get("restricted").and_then(Json::as_bool) != Some(true) {
            continue;
        }
        let mut allowed = Vec::new();
        for (client_name, client_obj) in client_entries {
            let has_forward = client_obj
                .get("allowedForwards")
                .and_then(Json::as_array)
                .is_some_and(|list| list.iter().any(|item| item.as_str() == Some(name.as_str())));
            if has_forward {
                allowed.push(client_name.as_str());
            }
        }
        if allowed.is_empty() {
            continue;
        }

        let Some(addr) = fwd.get("address").and_then(Json::as_str) else {
            return Err(format!("forward {name} missing address"));
        };
        let Some(tunnel_port) = fwd.get("tunnelPort").and_then(Json::as_u128) else {
            return Err(format!("forward {name} missing tunnelPort"));
        };
        let Some(target_address) = fwd.get("targetAddress").and_then(Json::as_str) else {
            return Err(format!("forward {name} missing targetAddress"));
        };
        let Some(target_port) = fwd.get("targetPort").and_then(Json::as_u128) else {
            return Err(format!("forward {name} missing targetPort"));
        };

        let Some(hostnames) = fwd
            .get("hostnames")
            .and_then(Json::as_array)
            .and_then(|list| list.iter().map(Json::as_str).collect::<Option<Vec<_>>>())
        else {
            return Err(format!("forward {name} missing hostnames"));
        };

        let expected_rule =
            |matcher: &str, values: &[&str], port: String, address: &str, target: u128| {
                Json::Object(vec![
                    ("auth_user".to_owned(), string_array(&allowed)),
                    ("network".to_owned(), Json::Str("tcp".to_owned())),
                    (matcher.to_owned(), string_array(values)),
                    ("port".to_owned(), Json::Array(vec![Json::Number(port)])),
                    ("action".to_owned(), Json::Str("route".to_owned())),
                    ("outbound".to_owned(), Json::Str("direct".to_owned())),
                    ("override_address".to_owned(), Json::Str(address.to_owned())),
                    ("override_port".to_owned(), Json::Number(target.to_string())),
                ])
            };

        expected.push(expected_rule(
            "ip_cidr",
            &[&format!("{addr}/32")],
            tunnel_port.to_string(),
            target_address,
            target_port,
        ));
        if !hostnames.is_empty() {
            let (address, target) = match fwd.get("proxyPort").and_then(Json::as_u128) {
                Some(proxy_port) => (LOOPBACK, proxy_port),
                None => (target_address, target_port),
            };
            expected.push(expected_rule(
                "domain",
                &hostnames,
                HOSTNAME_PORT.to_owned(),
                address,
                target,
            ));
        }
    }
    Ok(expected)
}

fn verify_server_routes(
    server: &Json,
    forwards: &Json,
    clients: &Json,
    closed_rules: &Json,
) -> Result<(), String> {
    let Some(rules) = server
        .get("route")
        .and_then(|route| route.get("rules"))
        .and_then(Json::as_array)
    else {
        return Err("server config missing route.rules array".to_owned());
    };
    let Some(closed) = closed_rules.as_array() else {
        return Err("closed rules must be a JSON array".to_owned());
    };

    let reject_private = Json::Object(vec![
        ("ip_is_private".to_owned(), Json::Bool(true)),
        ("action".to_owned(), Json::Str("reject".to_owned())),
    ]);
    if !rules
        .last()
        .is_some_and(|rule| rule.equals(&reject_private))
    {
        return Err("final route rule must reject private IP ranges".to_owned());
    }

    let expected_restricted = build_expected_restricted(forwards, clients)?;
    let actual_restricted: Vec<&Json> = rules
        .iter()
        .filter(|rule| is_restricted_route(rule))
        .collect();

    if actual_restricted.len() != expected_restricted.len()
        || !actual_restricted
            .iter()
            .zip(&expected_restricted)
            .all(|(actual, expected)| actual.equals(expected))
    {
        return Err("restricted forward rules do not match allowedForwards policy".to_owned());
    }

    let remaining: Vec<&Json> = rules
        .iter()
        .filter(|rule| !actual_restricted.iter().any(|r| r.equals(rule)))
        .collect();

    if remaining.len() != closed.len()
        || !remaining
            .iter()
            .zip(closed)
            .all(|(actual, expected)| actual.equals(expected))
    {
        return Err("unrestricted route rules diverged from closed baseline".to_owned());
    }

    Ok(())
}

fn run_capture(bin: &str, args: &[&str]) -> Result<String, String> {
    let out = Command::new(bin)
        .args(args)
        .output()
        .map_err(|err| format!("failed to run {bin}: {err}"))?;
    if !out.status.success() {
        let stderr = String::from_utf8_lossy(&out.stderr);
        return Err(format!(
            "{bin} {} exited with {}: {stderr}",
            args.join(" "),
            out.status
        ));
    }
    String::from_utf8(out.stdout).map_err(|err| format!("invalid utf-8 from {bin}: {err}"))
}

fn run_status(bin: &str, args: &[&str]) -> Result<(), String> {
    let out = Command::new(bin)
        .args(args)
        .output()
        .map_err(|err| format!("failed to run {bin}: {err}"))?;
    if out.status.success() {
        return Ok(());
    }
    let stderr = String::from_utf8_lossy(&out.stderr);
    Err(format!(
        "{bin} {} exited with {}: {stderr}",
        args.join(" "),
        out.status
    ))
}

fn load_json(path: &Path) -> Result<Json, String> {
    let raw = fs::read(path).map_err(|err| format!("failed to read {}: {err}", path.display()))?;
    parse_json(&raw).ok_or_else(|| format!("invalid JSON in {}", path.display()))
}

fn run() -> Result<(), String> {
    let args: Vec<String> = env::args().collect();
    if args.len() != 6 {
        return Err(
            "usage: reality-proxy-harness <settings> <forwards> <clients> <closed-rules> <profiles>"
                .to_owned(),
        );
    }

    let mut settings = load_json(Path::new(&args[1]))?;
    let forwards = load_json(Path::new(&args[2]))?;
    let clients = load_json(Path::new(&args[3]))?;
    let closed_rules = load_json(Path::new(&args[4]))?;
    let profiles_path = &args[5];

    let Some(client_entries) = clients.as_object() else {
        return Err("clients permissions must be a JSON object".to_owned());
    };
    let client_names: Vec<&str> = client_entries.iter().map(|(k, _)| k.as_str()).collect();

    let secrets_dir = Path::new("secrets");
    let users_dir = secrets_dir.join("users");
    fs::create_dir_all(&users_dir)
        .map_err(|err| format!("failed to create {}: {err}", users_dir.display()))?;

    let keypair = run_capture(SING_BOX_BIN, &["generate", "reality-keypair"])?;
    let (private_key, public_key) = parse_keypair(&keypair)?;
    fs::write(secrets_dir.join("private_key"), format!("{private_key}\n"))
        .map_err(|err| format!("failed to write private_key: {err}"))?;
    fs::write(secrets_dir.join("public_key"), format!("{public_key}\n"))
        .map_err(|err| format!("failed to write public_key: {err}"))?;

    let short_id = run_capture(SING_BOX_BIN, &["generate", "rand", "--hex", "8"])?;
    fs::write(
        secrets_dir.join("short_id"),
        format!("{}\n", short_id.trim()),
    )
    .map_err(|err| format!("failed to write short_id: {err}"))?;

    for name in &client_names {
        let uuid = run_capture(SING_BOX_BIN, &["generate", "uuid"])?;
        fs::write(users_dir.join(name), format!("{}\n", uuid.trim()))
            .map_err(|err| format!("failed to write uuid for {name}: {err}"))?;
    }

    replace_secrets(&mut settings)?;

    let mut server_json = String::new();
    settings.write_to(&mut server_json);
    server_json.push('\n');
    fs::write("server.json", server_json)
        .map_err(|err| format!("failed to write server.json: {err}"))?;

    run_status(SING_BOX_BIN, &["check", "-c", "server.json"])?;
    verify_server_routes(&settings, &forwards, &clients, &closed_rules)?;

    let pubkey_path = secrets_dir.join("public_key");
    let short_id_path = secrets_dir.join("short_id");
    let pubkey_str = pubkey_path.to_string_lossy();
    let short_id_str = short_id_path.to_string_lossy();

    for name in &client_names {
        let uuid_path = users_dir.join(name);
        let uuid_str = uuid_path.to_string_lossy();
        let client_json = run_capture(
            RENDER_BIN,
            &[
                "render",
                profiles_path,
                name,
                &uuid_str,
                &pubkey_str,
                &short_id_str,
            ],
        )?;
        fs::write("client.json", client_json)
            .map_err(|err| format!("failed to write client.json for {name}: {err}"))?;
        run_status(SING_BOX_BIN, &["check", "-c", "client.json"])?;
    }

    Ok(())
}

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(err) => {
            eprintln!("reality-proxy-harness: {err}");
            ExitCode::FAILURE
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn temp_dir(tag: &str) -> std::path::PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = env::temp_dir().join(format!(
            "reality-harness-{tag}-{}-{nanos}",
            std::process::id()
        ));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn parses_sing_box_keypair_output() {
        let sample = "PrivateKey: abc-123\nPublicKey: xyz-789\n";
        assert_eq!(parse_keypair(sample).unwrap(), ("abc-123", "xyz-789"));
        assert!(parse_keypair("PrivateKey: only\n").is_err());
    }

    #[test]
    fn substitutes_secret_objects_recursively() {
        let dir = temp_dir("secrets");
        let secret_file = dir.join("token");
        fs::write(&secret_file, "s3cr3t\n").unwrap();
        let path = secret_file.to_string_lossy();

        let raw = format!(r#"{{"a":[{{"_secret":"{path}"}}],"b":{{"_secret":"{path}"}}}}"#);
        let mut doc = parse_json(raw.as_bytes()).unwrap();
        replace_secrets(&mut doc).unwrap();

        let expected = parse_json(br#"{"a":["s3cr3t"],"b":"s3cr3t"}"#).unwrap();
        assert!(doc.equals(&expected));
        let _ = fs::remove_dir_all(dir);
    }

    fn forwards_with_target(target: &str) -> Json {
        let raw = format!(
            r#"{{
                "admin": {{"address": "10.0.0.1", "hostnames": ["admin.home"], "proxyPort": 8090, "tunnelPort": 8443, "targetAddress": "{target}", "targetPort": 8080, "restricted": true}},
                "open": {{"address": "10.0.0.2", "hostnames": ["open.home"], "tunnelPort": 80, "targetAddress": "127.0.0.1", "targetPort": 80, "restricted": false}}
            }}"#
        );
        parse_json(raw.as_bytes()).unwrap()
    }

    fn server_with(address_users: &str, hostname_users: &str) -> Json {
        let raw = format!(
            r#"{{
                "route": {{
                    "rules": [
                        {{"port": [53], "action": "hijack-dns"}},
                        {{
                            "auth_user": {address_users},
                            "network": "tcp",
                            "ip_cidr": ["10.0.0.1/32"],
                            "port": [8443],
                            "action": "route",
                            "outbound": "direct",
                            "override_address": "192.168.1.1",
                            "override_port": 8080
                        }},
                        {{
                            "auth_user": {hostname_users},
                            "network": "tcp",
                            "domain": ["admin.home"],
                            "port": [80],
                            "action": "route",
                            "outbound": "direct",
                            "override_address": "127.0.0.1",
                            "override_port": 8090
                        }},
                        {{"ip_is_private": true, "action": "reject"}}
                    ]
                }}
            }}"#
        );
        parse_json(raw.as_bytes()).unwrap()
    }

    #[test]
    fn verifies_restricted_forwards_and_rejects_drift() {
        let forwards = forwards_with_target("192.168.1.1");
        let clients = parse_json(
            br#"{
                "alice": {"allowedForwards": ["admin"]},
                "bob": {"allowedForwards": []}
            }"#,
        )
        .unwrap();
        let closed = parse_json(
            br#"[
                {"port": [53], "action": "hijack-dns"},
                {"ip_is_private": true, "action": "reject"}
            ]"#,
        )
        .unwrap();
        let server = server_with(r#"["alice"]"#, r#"["alice"]"#);

        assert!(verify_server_routes(&server, &forwards, &clients, &closed).is_ok());

        for tampered in [
            server_with(r#"["alice", "bob"]"#, r#"["alice"]"#),
            server_with(r#"["alice"]"#, r#"["alice", "bob"]"#),
        ] {
            assert!(verify_server_routes(&tampered, &forwards, &clients, &closed).is_err());
        }

        let retargeted = forwards_with_target("192.168.1.2");
        assert!(verify_server_routes(&server, &retargeted, &clients, &closed).is_err());
    }
}
