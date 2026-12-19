{
  config,
  lib,
  pkgs,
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

  apply =
    pkgs.runCommandLocal "traffic-shaping-apply" {
      nativeBuildInputs = [pkgs.gcc pkgs.rustc];
      meta.mainProgram = "traffic-shaping-apply";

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
    } ''
      mkdir -p "$out/bin"
      rustc -O -D warnings -C strip=symbols --edition 2021 -o "$out/bin/traffic-shaping-apply" ${./traffic-shaping.rs}
    '';
in {
  imports = map (option: mkRenamedOptionModule ["modules" "services" "uploadShaper" option] ["modules" "services" "trafficShaping" option]) [
    "enable"
    "interface"
    "uploadKbit"
    "burstBytes"
    "peakKbit"
  ];

  options.modules.services.trafficShaping = {
    enable = mkEnableOption ''
      a token bucket on the uplink interface that copies the ISP's upload policer
      with a margin, with fq under it

      The policer lets a burst through above its rate and then drops what goes
      over it. A smaller and slower bucket here uses that burst for short
      uploads, never empties the ISP's bucket, and keeps the queue on this
      machine, where fq keeps flows apart and paces them without drops
    '';

    interface = mkOption {
      type = str;
      example = "enp6s0";
      description = "Interface whose outgoing traffic is shaped";
    };

    uploadKbit = mkOption {
      type = ints.positive;
      example = 19000;
      description = "Rate the bucket refills at in kbit/s, a little below the rate the line keeps up for minutes";
    };

    burstBytes = mkOption {
      type = ints.positive;
      example = 2500000;
      description = "Bucket size in bytes, smaller than the burst the ISP lets through before it starts dropping";
    };

    peakKbit = mkOption {
      type = nullOr ints.positive;
      default = null;
      example = 36000;
      description = "Highest rate in kbit/s while the bucket holds tokens, or null for single-rate shaping without a peak cap";
    };

    latencyMs = mkOption {
      type = ints.positive;
      default = 300;
      description = "Maximum milliseconds a packet may wait in the token bucket queue before being dropped";
    };

    flowLimit = mkOption {
      type = ints.positive;
      default = 300;
      description = "Maximum packets held per flow inside the child fq scheduler";
    };

    tcpSmallQueueBytes = mkOption {
      type = nullOr ints.positive;
      default = 256 * 1024;
      description = "Cap for net.ipv4.tcp_limit_output_bytes while shaping narrow uplinks, or null to keep the kernel default";
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.peakKbit == null || cfg.peakKbit > cfg.uploadKbit;
        message = "modules.services.trafficShaping.peakKbit is not above uploadKbit, so the bucket could never be spent faster than it refills. Raise peakKbit or set it to null";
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
