{
  config,
  lib,
  pkgs,
  rust,
  utils,
  ...
}: let
  inherit (lib.lists) optionals;
  inherit (lib.meta) getExe getExe';
  inherit (lib.modules) mkIf mkRenamedOptionModule;
  inherit (lib.options) mkEnableOption mkOption;
  inherit (lib.types) ints nullOr str;

  cfg = config.modules.services.trafficShaping;

  device = "sys-subsystem-net-devices-${utils.escapeSystemdPath cfg.interface}.device";
  tc = getExe' pkgs.iproute2 "tc";
  ip = getExe' pkgs.iproute2 "ip";
  frameBytes = 1514;
  downloadDevice = "ifb-download";
  shapesDownload = cfg.downloadKbit != null;

  apply = rust.mkRustTool {
    inherit pkgs;
    name = "traffic-shaping-apply";
    src = "networking/traffic-shaping.rs";
    env = {
      TC_BIN = tc;
      IP_BIN = ip;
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
      TS_DOWNLOAD_KBIT =
        if shapesDownload
        then toString cfg.downloadKbit
        else "";
      TS_DOWNLOAD_OVERHEAD = toString cfg.downloadOverheadBytes;
      TS_DOWNLOAD_DEVICE = downloadDevice;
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
    enable = mkEnableOption "traffic shaping with tbf and fq for uploads and optional cake for downloads";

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

    downloadKbit = mkOption {
      type = nullOr ints.positive;
      default = null;
      example = 92000;
      description = "Download rate in kbit/s that cake holds this machine to, or null to leave downloads alone. It covers everything the interface receives, local network traffic included, and cannot see downloads of other devices";
    };

    downloadOverheadBytes = mkOption {
      type = ints.unsigned;
      default = 46;
      description = "Bytes the wire adds to each IP packet. The default fits PPPoE over Ethernet, and plain Ethernet needs 38";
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
      kernelModules = ["sch_tbf" "sch_fq"] ++ optionals shapesDownload ["ifb" "sch_cake" "sch_ingress" "cls_matchall" "act_mirred"];
      kernel.sysctl = mkIf (cfg.tcpSmallQueueBytes != null) {
        "net.ipv4.tcp_limit_output_bytes" = cfg.tcpSmallQueueBytes;
      };
    };

    networking = mkIf shapesDownload {
      dhcpcd.denyInterfaces = [downloadDevice];
      networkmanager.unmanaged = ["interface-name:${downloadDevice}"];
    };

    systemd.services.traffic-shaping = {
      description = "Shape traffic on ${cfg.interface}";
      bindsTo = [device];
      after = [device];
      wantedBy = [device "multi-user.target"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = getExe apply;
        ExecStop =
          [(utils.escapeSystemdExecArgs ["-${tc}" "qdisc" "del" "dev" cfg.interface "root"])]
          ++ optionals shapesDownload [
            (utils.escapeSystemdExecArgs ["-${tc}" "qdisc" "del" "dev" cfg.interface "ingress"])
            (utils.escapeSystemdExecArgs ["-${ip}" "link" "del" downloadDevice])
          ];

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
