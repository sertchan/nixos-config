{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib.meta) getExe;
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
  rootDir = {
    mode = "0755";
    user = "root";
    group = "root";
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

  raplExporter =
    pkgs.runCommandLocal "hostmetrics-rapl" {
      nativeBuildInputs = [pkgs.gcc pkgs.rustc];
      meta.mainProgram = "hostmetrics-rapl";
    } ''
      mkdir -p "$out/bin"
      rustc -O -D warnings -C strip=symbols --edition 2021 -o "$out/bin/hostmetrics-rapl" ${./rapl.rs}
    '';

  perfScript = pkgs.writeShellApplication {
    name = "stella-metrics-perf";
    runtimeInputs = [pkgs.coreutils pkgs.gawk pkgs.perf];
    text = ''
      ev=""
      for d in /sys/bus/event_source/devices/*; do
        for e in "$d"/events/*-busy "$d"/events/data_read "$d"/events/data_write; do
          [ -e "$e" ] || continue
          ev="$ev,$(basename "$d")/$(basename "$e")/"
        done
      done
      ev="$ev,instructions,cycles"
      perf stat -a -x, -I 5000 -e "''${ev#,}" -- sleep infinity 2>&1 >/dev/null | awk -f ${./perf.awk}
    '';
  };

  cpuScript = pkgs.writeShellApplication {
    name = "hostmetrics-cpu";
    runtimeInputs = [pkgs.coreutils pkgs.gawk config.boot.kernelPackages.turbostat];
    text = ''
      stdbuf -oL turbostat --quiet --Summary --interval 5 | awk -f ${./turbostat.awk}
    '';
  };

  nvmeScript = pkgs.writeShellApplication {
    name = "hostmetrics-nvme";
    runtimeInputs = [pkgs.coreutils pkgs.jq pkgs.smartmontools];
    text = ''
      out=${hostmetricsDir}
      prom_tmp=${metricsDir}/nvme.prom.tmp
      : > "$prom_tmp"
      for d in /dev/nvme[0-9]; do
        [ -e "$d" ] || continue
        smartctl --json=c --all "$d" > "$out/smart.json.tmp" || true
        jq -r --arg d "''${d#/dev/}" -f ${./nvme.jq} "$out/smart.json.tmp" >> "$prom_tmp" || true
        if [ "$d" = "/dev/nvme0" ] && [ -s "$out/smart.json.tmp" ]; then
          mv "$out/smart.json.tmp" "$out/smart.json"
        else
          rm -f "$out/smart.json.tmp"
        fi
      done
      if [ -s "$prom_tmp" ]; then
        mv "$prom_tmp" ${metricsDir}/nvme.prom
      else
        rm -f "$prom_tmp"
      fi
    '';
  };
in {
  imports = [
    (mkRenamedOptionModule ["modules" "services" "hostMetrics" "enable"] ["modules" "services" "stella" "metrics" "enable"])
  ];

  options.modules.services.stella.metrics.enable =
    mkEnableOption "root-only hardware counter exporters for Stella telemetry"
    // {
      default = stella.enable;
      defaultText = literalExpression "config.modules.services.stella.enable";
    };

  config = mkIf cfg.enable {
    systemd = {
      tmpfiles.settings = {
        "10-stella-metrics".${metricsDir}.d = rootDir;
        "10-hostmetrics".${hostmetricsDir}.d = rootDir;
      };

      services = {
        stella-metrics-perf = {
          description = "Export GPU engine busy time and DRAM bandwidth from perf counters for unprivileged readers";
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
              ExecStart = getExe perfScript;
            };
        };

        hostmetrics-cpu = {
          description = "Export turbostat package C-states, busy frequency and power for unprivileged readers";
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
              ExecStart = getExe cpuScript;
            };
        };

        hostmetrics = {
          description = "Export RAPL energy counters for unprivileged readers";
          wantedBy = [multiUser];
          after = [tmpfilesUnit];
          serviceConfig =
            commonHardening
            // {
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
          description = "Export NVMe SMART health counters for unprivileged readers";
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
              ExecStart = getExe nvmeScript;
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
