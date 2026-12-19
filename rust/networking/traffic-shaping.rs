#![forbid(unsafe_code)]

use std::process::{self, Command};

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

fn run_tc(args: &[String]) {
    let status = Command::new(TC_BIN).args(args).status();
    if !status.is_ok_and(|s| s.success()) {
        eprintln!("tc {} failed", args.join(" "));
        process::exit(1);
    }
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
    run_tc(&tbf);
    run_tc(&fq);
}

#[cfg(test)]
mod tests {
    use super::*;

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
