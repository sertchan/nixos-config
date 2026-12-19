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
  inherit (lib.strings) escapeShellArg;
  inherit (lib.types) ints str;

  cfg = config.modules.services.trafficShaping;

  device = "sys-subsystem-net-devices-${utils.escapeSystemdPath cfg.interface}.device";
  tc = getExe' pkgs.iproute2 "tc";
  frameBytes = 1514;
  flowQueuePackets = 300;
  bucketWaitMs = 300;

  apply = pkgs.writeShellApplication {
    name = "traffic-shaping-apply";
    runtimeInputs = [pkgs.iproute2];
    text = ''
      dev=${escapeShellArg cfg.interface}
      tc qdisc replace dev "$dev" root handle 1: tbf rate ${toString cfg.uploadKbit}kbit burst ${toString cfg.burstBytes} peakrate ${toString cfg.peakKbit}kbit mtu ${toString frameBytes} latency ${toString bucketWaitMs}ms
      tc qdisc replace dev "$dev" parent 1:1 fq flow_limit ${toString flowQueuePackets}
    '';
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
      example = 3000000;
      description = "Bucket size in bytes, smaller than the burst the ISP lets through before it starts dropping";
    };

    peakKbit = mkOption {
      type = ints.positive;
      example = 38000;
      description = "Highest rate in kbit/s while the bucket holds tokens, below the rate the line takes without loss";
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.peakKbit > cfg.uploadKbit;
        message = "modules.services.trafficShaping.peakKbit is not above uploadKbit, so the bucket could never be spent faster than it refills. Raise peakKbit";
      }
    ];

    boot.kernelModules = ["sch_tbf" "sch_fq"];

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
