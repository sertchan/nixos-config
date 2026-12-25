#![forbid(unsafe_code)]

use std::process::{self, Command, Stdio};

const TC_BIN: &str = match option_env!("TC_BIN") {
    Some(v) => v,
    None => "tc",
};

const INTERFACE: &str = match option_env!("TS_INTERFACE") {
    Some(v) => v,
    None => "",
};

const UPLOAD_KBIT: &str = match option_env!("TS_UPLOAD_KBIT") {
    Some(v) => v,
    None => "0",
};

const BURST_BYTES: &str = match option_env!("TS_BURST_BYTES") {
    Some(v) => v,
    None => "0",
};

const PEAK_KBIT: &str = match option_env!("TS_PEAK_KBIT") {
    Some(v) => v,
    None => "",
};

const FRAME_BYTES: &str = match option_env!("TS_FRAME_BYTES") {
    Some(v) => v,
    None => "1514",
};

const LATENCY_MS: &str = match option_env!("TS_LATENCY_MS") {
    Some(v) => v,
    None => "300",
};

const FLOW_LIMIT: &str = match option_env!("TS_FLOW_LIMIT") {
    Some(v) => v,
    None => "300",
};

const IP_BIN: &str = match option_env!("IP_BIN") {
    Some(v) => v,
    None => "ip",
};

const DOWNLOAD_KBIT: &str = match option_env!("TS_DOWNLOAD_KBIT") {
    Some(v) => v,
    None => "",
};

const DOWNLOAD_OVERHEAD: &str = match option_env!("TS_DOWNLOAD_OVERHEAD") {
    Some(v) => v,
    None => "0",
};

const DOWNLOAD_DEVICE: &str = match option_env!("TS_DOWNLOAD_DEVICE") {
    Some(v) => v,
    None => "ifb-download",
};

const MIN_FRAME_BYTES: &str = "84";

fn owned(args: &[&str]) -> Vec<String> {
    args.iter().map(|arg| (*arg).to_owned()).collect()
}

fn build_cake_args(device: &str, download_kbit: &str, overhead: &str) -> Vec<String> {
    let rate = format!("{download_kbit}kbit");
    owned(&[
        "qdisc",
        "replace",
        "dev",
        device,
        "root",
        "cake",
        "bandwidth",
        &rate,
        "overhead",
        overhead,
        "mpu",
        MIN_FRAME_BYTES,
        "dual-dsthost",
        "ingress",
    ])
}

fn build_redirect_args(interface: &str, device: &str) -> Vec<String> {
    owned(&[
        "filter", "add", "dev", interface, "parent", "ffff:", "protocol", "all", "matchall",
        "action", "mirred", "egress", "redirect", "dev", device,
    ])
}

fn build_tbf_args(
    interface: &str,
    upload_kbit: &str,
    burst_bytes: &str,
    peak_kbit: &str,
    frame_bytes: &str,
    latency_ms: &str,
) -> Vec<String> {
    let mut args = vec![
        "qdisc".to_owned(),
        "replace".to_owned(),
        "dev".to_owned(),
        interface.to_owned(),
        "root".to_owned(),
        "handle".to_owned(),
        "1:".to_owned(),
        "tbf".to_owned(),
        "rate".to_owned(),
        format!("{upload_kbit}kbit"),
        "burst".to_owned(),
        burst_bytes.to_owned(),
    ];
    if !peak_kbit.is_empty() {
        args.push("peakrate".to_owned());
        args.push(format!("{peak_kbit}kbit"));
        args.push("mtu".to_owned());
        args.push(frame_bytes.to_owned());
    }
    args.push("latency".to_owned());
    args.push(format!("{latency_ms}ms"));
    args
}

fn build_fq_args(interface: &str, flow_limit: &str) -> Vec<String> {
    vec![
        "qdisc".to_owned(),
        "replace".to_owned(),
        "dev".to_owned(),
        interface.to_owned(),
        "parent".to_owned(),
        "1:1".to_owned(),
        "fq".to_owned(),
        "flow_limit".to_owned(),
        flow_limit.to_owned(),
    ]
}

fn run(bin: &str, args: &[String]) {
    let status = Command::new(bin).args(args).status();
    if !status.is_ok_and(|s| s.success()) {
        eprintln!("{bin} {} failed", args.join(" "));
        process::exit(1);
    }
}

fn remove_if_present(bin: &str, args: &[&str]) {
    let _ = Command::new(bin).args(args).stderr(Stdio::null()).status();
}

fn shape_download() {
    remove_if_present(TC_BIN, &["qdisc", "del", "dev", INTERFACE, "ingress"]);
    remove_if_present(IP_BIN, &["link", "del", DOWNLOAD_DEVICE]);
    if DOWNLOAD_KBIT.is_empty() {
        return;
    }
    run(
        IP_BIN,
        &owned(&["link", "add", DOWNLOAD_DEVICE, "type", "ifb"]),
    );
    run(IP_BIN, &owned(&["link", "set", DOWNLOAD_DEVICE, "up"]));
    run(
        TC_BIN,
        &build_cake_args(DOWNLOAD_DEVICE, DOWNLOAD_KBIT, DOWNLOAD_OVERHEAD),
    );
    run(
        TC_BIN,
        &owned(&[
            "qdisc", "add", "dev", INTERFACE, "handle", "ffff:", "ingress",
        ]),
    );
    run(TC_BIN, &build_redirect_args(INTERFACE, DOWNLOAD_DEVICE));
}

fn main() {
    if INTERFACE.is_empty() {
        eprintln!("TS_INTERFACE is empty");
        process::exit(1);
    }
    let tbf = build_tbf_args(
        INTERFACE,
        UPLOAD_KBIT,
        BURST_BYTES,
        PEAK_KBIT,
        FRAME_BYTES,
        LATENCY_MS,
    );
    let fq = build_fq_args(INTERFACE, FLOW_LIMIT);
    run(TC_BIN, &tbf);
    run(TC_BIN, &fq);
    shape_download();
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn builds_download_cake_and_redirect_arguments() {
        assert_eq!(
            build_cake_args("ifb-download", "92000", "46").join(" "),
            "qdisc replace dev ifb-download root cake bandwidth 92000kbit overhead 46 mpu 84 dual-dsthost ingress"
        );
        assert_eq!(
            build_redirect_args("wlp0s20f3", "ifb-download").join(" "),
            "filter add dev wlp0s20f3 parent ffff: protocol all matchall action mirred egress redirect dev ifb-download"
        );
    }

    #[test]
    fn builds_dual_rate_and_single_rate_tbf_arguments() {
        let dual = build_tbf_args("wlp0s20f3", "19000", "2500000", "36000", "1514", "300");
        assert_eq!(
            dual,
            vec![
                "qdisc",
                "replace",
                "dev",
                "wlp0s20f3",
                "root",
                "handle",
                "1:",
                "tbf",
                "rate",
                "19000kbit",
                "burst",
                "2500000",
                "peakrate",
                "36000kbit",
                "mtu",
                "1514",
                "latency",
                "300ms"
            ]
        );

        let single = build_tbf_args("enp6s0", "50000", "1000000", "", "1514", "200");
        assert!(!single.iter().any(|arg| arg == "peakrate"));
        assert!(single.ends_with(&["latency".to_owned(), "200ms".to_owned()]));
    }
}
