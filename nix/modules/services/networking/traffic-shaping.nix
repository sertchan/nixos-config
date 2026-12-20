{
  config,
  lib,
  pkgs,
  rust,
  utils,
  ...
}: let
  inherit (lib.meta) getExe getExe';
  inherit (lib.modules) mkIf mkRenamedOptionModule;
  inherit (lib.options) mkEnableOption mkOption;
  inherit (lib.types) ints nullOr str;

  cfg = config.modules.services.trafficShaping;

  device = "sys-subsystem-net-devices-${utils.escapeSystemdPath cfg.interface}.device";
  tc = getExe' pkgs.iproute2 "tc";
  frameBytes = 1514;

  apply = rust.mkRustTool {
    inherit pkgs;
    name = "traffic-shaping-apply";
    src = "networking/traffic-shaping.rs";
    env = {
      TC_BIN = tc;
      TS_INTERFACE = cfg.interface;
      TS_UPLOAD_KBIT = toString cfg.uploadKbit;
      TS_BURST_BYTES = toString cfg.burstBytes;
      TS_PEAK_KBIT =
        if cfg.peakKbit != null
        then toString cfg.peakKbit
        else "";
      TS_FRAME_BYTES = toString frameBytes;
      TS_LATENCY_MS = toString cfg.latencyMs;
      TS_FLOW_LIMIT = toString cfg.flowLimit;
    };
  };
in {
  imports = map (option: mkRenamedOptionModule ["modules" "services" "uploadShaper" option] ["modules" "services" "trafficShaping" option]) [
    "enable"
    "interface"
    "uploadKbit"
    "burstBytes"
    "peakKbit"
  ];

  options.modules.services.trafficShaping = {
    enable = mkEnableOption "tbf + fq upload shaper to stay under the ISP policer";

    interface = mkOption {
      type = str;
      example = "enp6s0";
      description = "Network interface to shape";
    };

    uploadKbit = mkOption {
      type = ints.positive;
      example = 19000;
      description = "Sustained upload rate in kbit/s (set slightly below your line rate)";
    };

    burstBytes = mkOption {
      type = ints.positive;
      example = 2500000;
      description = "Token bucket burst size in bytes";
    };

    peakKbit = mkOption {
      type = nullOr ints.positive;
      default = null;
      example = 36000;
      description = "Optional peak rate in kbit/s while the bucket has tokens, or null for single-rate";
    };

    latencyMs = mkOption {
      type = ints.positive;
      default = 300;
      description = "Max queue latency in milliseconds before tbf drops packets";
    };

    flowLimit = mkOption {
      type = ints.positive;
      default = 300;
      description = "Max queued packets per flow in fq";
    };

    tcpSmallQueueBytes = mkOption {
      type = nullOr ints.positive;
      default = 256 * 1024;
      description = "net.ipv4.tcp_limit_output_bytes cap while shaping, or null for the kernel default";
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.peakKbit == null || cfg.peakKbit > cfg.uploadKbit;
        message = "trafficShaping.peakKbit must be higher than uploadKbit (or null)";
      }
    ];

    boot = {
      kernelModules = ["sch_tbf" "sch_fq"];
      kernel.sysctl = mkIf (cfg.tcpSmallQueueBytes != null) {
        "net.ipv4.tcp_limit_output_bytes" = cfg.tcpSmallQueueBytes;
      };
    };

    systemd.services.traffic-shaping = {
      description = "Shape uploads on ${cfg.interface} with a token bucket and fq";
      bindsTo = [device];
      after = [device];
      wantedBy = [device "multi-user.target"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = getExe apply;
        ExecStop = utils.escapeSystemdExecArgs ["-${tc}" "qdisc" "del" "dev" cfg.interface "root"];
        AmbientCapabilities = ["CAP_NET_ADMIN"];
        CapabilityBoundingSet = ["CAP_NET_ADMIN"];
        DevicePolicy = "closed";
        DynamicUser = true;
        KeyringMode = "private";
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateIPC = true;
        PrivateTmp = true;
        ProcSubset = "pid";
        ProtectClock = true;
        ProtectControlGroups = true;
        ProtectHome = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        ProtectProc = "invisible";
        ProtectSystem = "strict";
        RemoveIPC = true;
        RestrictAddressFamilies = ["AF_NETLINK"];
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        SystemCallArchitectures = "native";
        SystemCallErrorNumber = "EPERM";
        SystemCallFilter = ["@system-service" "~@privileged @resources"];
        UMask = "0077";
      };
    };
  };
}
