{
  config,
  lib,
  pkgs,
  rust,
  ...
}: let
  inherit (lib.meta) getExe getExe';
  inherit (lib.modules) mkIf mkRenamedOptionModule;
  inherit (lib.options) literalExpression mkEnableOption;

  stella = config.modules.services.stella;
  cfg = stella.metrics;

  metricsDir = "/run/stella-metrics";
  hostmetricsDir = "/run/hostmetrics";
  cpuDir = "/run/hostmetrics-cpu";
  multiUser = "multi-user.target";
  tmpfilesUnit = "systemd-tmpfiles-setup.service";
  perfSyscallFilter = ["@system-service" "perf_event_open" "~@privileged"];
  raplUser = "hostmetrics-rapl";
  metricsGroup = "hostmetrics";
  powercapGroup = "powercap";
  sharedMetricsDir = {
    mode = "0775";
    user = "root";
    group = config.users.groups.${metricsGroup}.name;
  };

  commonHardening = {
    Nice = 19;
    IOSchedulingClass = "idle";
    UMask = "0022";
    NoNewPrivileges = true;
    ProtectSystem = "strict";
    ReadWritePaths = [metricsDir];
    ProtectHome = true;
    PrivateIPC = true;
    PrivateTmp = true;
    PrivateNetwork = true;
    RemoveIPC = true;
    RestrictAddressFamilies = "none";
    ProtectHostname = true;
    ProtectClock = true;
    ProtectKernelLogs = true;
    ProtectKernelModules = true;
    ProtectKernelTunables = true;
    ProtectControlGroups = true;
    ProtectProc = "invisible";
    LockPersonality = true;
    MemoryDenyWriteExecute = true;
    RestrictNamespaces = true;
    RestrictRealtime = true;
    RestrictSUIDSGID = true;
    KeyringMode = "private";
    SystemCallArchitectures = "native";
    SystemCallErrorNumber = "EPERM";
    SystemCallFilter = ["@system-service" "~@privileged @resources"];
  };

  raplExporter = rust.mkRustTool {
    inherit pkgs;
    name = "hostmetrics-rapl";
    src = "stella/rapl.rs";
  };

  perfExporter = rust.mkRustTool {
    inherit pkgs;
    name = "stella-metrics-perf";
    src = "stella/perf.rs";
    env = {
      PERF_BIN = getExe pkgs.perf;
      SLEEP_BIN = getExe' pkgs.coreutils "sleep";
    };
  };

  cpuExporter = rust.mkRustTool {
    inherit pkgs;
    name = "hostmetrics-cpu";
    src = "stella/turbostat.rs";
    env = {
      STDBUF_BIN = getExe' pkgs.coreutils "stdbuf";
      TURBOSTAT_BIN = getExe config.boot.kernelPackages.turbostat;
    };
  };

  nvmeExporter = rust.mkRustTool {
    inherit pkgs;
    name = "hostmetrics-nvme";
    src = "stella/nvme.rs";
    useJson = true;
    env = {
      SMARTCTL_BIN = getExe' pkgs.smartmontools "smartctl";
      HOSTMETRICS_DIR = hostmetricsDir;
      METRICS_DIR = metricsDir;
    };
  };
in {
  imports = [
    (mkRenamedOptionModule ["modules" "services" "hostMetrics" "enable"] ["modules" "services" "stella" "metrics" "enable"])
  ];

  options.modules.services.stella.metrics.enable =
    mkEnableOption "hardware counter exporters for Stella"
    // {
      default = stella.enable;
      defaultText = literalExpression "config.modules.services.stella.enable";
    };

  config = mkIf cfg.enable {
    users = {
      groups = {
        ${metricsGroup} = {};
        ${powercapGroup} = {};
      };
      users.${raplUser} = {
        isSystemUser = true;
        group = config.users.groups.${metricsGroup}.name;
        extraGroups = [config.users.groups.${powercapGroup}.name];
        description = "Stella RAPL metrics exporter";
        shell = getExe' pkgs.shadow "nologin";
      };
    };

    services.udev.extraRules = ''
      ACTION=="add|change", SUBSYSTEM=="powercap", RUN+="${getExe' pkgs.coreutils "chgrp"} ${config.users.groups.${powercapGroup}.name} /sys%p/energy_uj", RUN+="${getExe' pkgs.coreutils "chmod"} g+r /sys%p/energy_uj"
    '';

    systemd = {
      tmpfiles.settings = {
        "10-stella-metrics".${metricsDir}.d = sharedMetricsDir;
        "10-hostmetrics".${hostmetricsDir}.d = sharedMetricsDir;
        "10-powercap"."/sys/class/powercap/intel-rapl*/energy_uj".z = {
          mode = "0440";
          user = "root";
          group = config.users.groups.${powercapGroup}.name;
        };
      };

      services = {
        stella-metrics-perf = {
          description = "Export perf GPU and memory counters for Stella";
          wantedBy = [multiUser];
          after = [tmpfilesUnit];
          serviceConfig =
            commonHardening
            // {
              Restart = "always";
              RestartSec = 30;
              PrivateDevices = true;
              CapabilityBoundingSet = "CAP_PERFMON";
              SystemCallFilter = perfSyscallFilter;
              MemoryMax = "64M";
              TasksMax = 16;
              ExecStart = getExe perfExporter;
            };
        };

        hostmetrics-cpu = {
          description = "Export turbostat CPU counters for Stella";
          wantedBy = [multiUser];
          after = [tmpfilesUnit];
          serviceConfig =
            commonHardening
            // {
              Restart = "always";
              RestartSec = 5;
              RuntimeDirectory = "hostmetrics-cpu";
              RuntimeDirectoryMode = "0755";
              ReadWritePaths = [metricsDir cpuDir];
              DevicePolicy = "closed";
              DeviceAllow = [
                "char-cpu/msr r"
                "/dev/cpu_dma_latency r"
              ];
              CapabilityBoundingSet = "CAP_SYS_RAWIO CAP_PERFMON";
              SystemCallFilter = perfSyscallFilter;
              MemoryMax = "64M";
              TasksMax = 16;
              ExecStart = getExe cpuExporter;
            };
        };

        hostmetrics = {
          description = "Export RAPL energy counters for Stella";
          wantedBy = [multiUser];
          after = [tmpfilesUnit];
          serviceConfig =
            commonHardening
            // {
              User = config.users.users.${raplUser}.name;
              Group = config.users.groups.${metricsGroup}.name;
              SupplementaryGroups = [config.users.groups.${powercapGroup}.name];
              Restart = "always";
              RestartSec = 5;
              ReadWritePaths = [metricsDir hostmetricsDir];
              PrivateDevices = true;
              CapabilityBoundingSet = "";
              MemoryMax = "16M";
              TasksMax = 4;
              ExecStart = getExe raplExporter;
            };
        };

        hostmetrics-nvme = {
          description = "Export NVMe SMART counters for Stella";
          after = [tmpfilesUnit];
          serviceConfig =
            commonHardening
            // {
              Type = "oneshot";
              ReadWritePaths = [metricsDir hostmetricsDir];
              DevicePolicy = "closed";
              DeviceAllow = ["char-nvme rw"];
              CapabilityBoundingSet = "CAP_SYS_ADMIN";
              MemoryMax = "64M";
              TasksMax = 16;
              ExecStart = getExe nvmeExporter;
            };
        };
      };

      timers.hostmetrics-nvme = {
        description = "Refresh NVMe SMART health counters every minute";
        wantedBy = ["timers.target"];
        timerConfig = {
          OnBootSec = "0";
          OnUnitActiveSec = "60s";
          AccuracySec = "5s";
        };
      };
    };
  };
}
