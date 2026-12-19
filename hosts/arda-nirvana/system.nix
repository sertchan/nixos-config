{
  config,
  lib,
  modulesPath,
  pkgs,
  ...
}: let
  inherit (lib.meta) getExe;
  inherit (lib.modules) mkDefault;

  mib = 1024 * 1024;
  dirtyBackgroundBytes = 64 * mib;
  dirtyBytes = 256 * mib;
  socketDefaultBufferBytes = mib;

  metricsHardening = {
    Nice = 19;
    IOSchedulingClass = "idle";
    Restart = "always";
    UMask = "0022";
    NoNewPrivileges = true;
    ProtectSystem = "strict";
    ReadWritePaths = ["/run/stella-metrics"];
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
    LockPersonality = true;
    MemoryDenyWriteExecute = true;
    RestrictNamespaces = true;
    RestrictRealtime = true;
    RestrictSUIDSGID = true;
    KeyringMode = "private";
    SystemCallArchitectures = "native";
    SystemCallFilter = "@system-service";
  };

  turbostatProm = pkgs.writeText "turbostat-prom.awk" ''
    function v(k) { return (k in h) ? $(h[k]) : "" }
    function p(name, x) { if (x ~ /^[0-9.]+$/) printf "%s %s\n", name, x }
    NR == 1 { for (i = 1; i <= NF; i++) h[$i] = i; next }
    NR == 2 {
      p("stella_cpu_busy_mhz", v("Bzy_MHz"))
      p("stella_cpu_package_power_limited_percent", v("PKG_%"))
      p("stella_cpu_package_c2_percent", v("Pkg%pc2"))
      deep = ""
      for (k in h) if (k ~ /^Pk(g)?%pc([6-9]|10)$/ && $(h[k]) ~ /^[0-9.]+$/) deep += $(h[k])
      if (deep != "") p("stella_cpu_package_deep_idle_percent", sprintf("%.2f", deep))
      best = -1
      for (k in h) if (k ~ /^CPU%c[0-9]+$/) { n = substr(k, 6) + 0; if (n > best) { best = n; bk = k } }
      if (best >= 0) p("stella_cpu_core_deepest_idle_percent", $(h[bk]))
      p("stella_cpu_uncore_mhz", v("UncMHz"))
      p("stella_cpu_llc_hit_percent", v("LLC%hit"))
      if (v("LLCMRPS") ~ /^[0-9.]+$/) p("stella_cpu_llc_references_per_second", sprintf("%.0f", v("LLCMRPS") * 1000000))
      if (v("GFX%rc6") ~ /^[0-9.]+$/) p("stella_gpu_busy_percent", sprintf("%.2f", 100 - v("GFX%rc6")))
      p("stella_gpu_mhz", v("GFXMHz"))
    }
  '';
  nvmeProm = pkgs.writeText "nvme-prom.jq" ''
    .nvme_smart_health_information_log as $h
    | "{device=\"\($d)\"}" as $l
    | "stella_nvme_written_bytes_total\($l) \($h.data_units_written * 512000)",
      "stella_nvme_read_bytes_total\($l) \($h.data_units_read * 512000)",
      "stella_nvme_percentage_used\($l) \($h.percentage_used)",
      "stella_nvme_available_spare_percent\($l) \($h.available_spare)",
      "stella_nvme_media_errors_total\($l) \($h.media_errors)",
      "stella_nvme_error_log_entries_total\($l) \($h.num_err_log_entries)",
      (.nvme_error_information_log.table[0]? // empty
        | "stella_nvme_last_error_code\($l) \(.status_field.status_code_type * 256 + .status_field.status_code)",
          "stella_nvme_last_error_queue\($l) \(.submission_queue_id)")
  '';
  perfProm = pkgs.writeText "perf-prom.awk" ''
    BEGIN {
      FS = ","
      name["rcs"] = "render"
      name["vcs"] = "video"
      name["vecs"] = "video_enhance"
      name["bcs"] = "copy"
      name["ccs"] = "compute"
      out = "/run/stella-metrics/perf.prom.tmp"
    }
    function flush(span) {
      if (span <= 0) return
      for (c in busy) if (c in name) printf "stella_gpu_%s_busy_percent %.2f\n", name[c], busy[c] / (span * 1e9) * 100 > out
      if (seen_rd) printf "stella_memory_read_bytes_per_second %.0f\n", rd * 1048576 / span > out
      if (seen_wr) printf "stella_memory_write_bytes_per_second %.0f\n", wr * 1048576 / span > out
      if (seen_ins) printf "stella_cpu_instructions_total %.0f\nstella_cpu_cycles_total %.0f\n", ins, cyc > out
      close(out)
      system("mv " out " /run/stella-metrics/perf.prom")
      delete busy
      rd = 0; wr = 0; seen_rd = 0; seen_wr = 0
    }
    $1 ~ /^ *[0-9.]+$/ && $2 ~ /^ *[0-9.]+$/ {
      t = $1 + 0
      if (t != cur) { flush(cur - last); last = cur; cur = t }
      ev = $4
      if (ev ~ /-busy/) {
        split(ev, a, "/"); e = a[2]; sub(/-busy$/, "", e); c = e; sub(/[0-9]+$/, "", c)
        if ($2 + 0 > busy[c]) busy[c] = $2 + 0
      } else if (ev ~ /data_read/ && $3 ~ /MiB/) { rd += $2; seen_rd = 1 }
      else if (ev ~ /data_write/ && $3 ~ /MiB/) { wr += $2; seen_wr = 1 }
      else if (ev ~ /instructions/) { ins += $2; seen_ins = 1 }
      else if (ev ~ /cycles/) { cyc += $2 }
      fflush()
    }
  '';
in {
  imports = [(modulesPath + "/installer/scan/not-detected.nix")];

  boot = {
    initrd = {
      availableKernelModules = [
        "xhci_pci"
        "ahci"
        "nvme"
        "usbhid"
        "usb_storage"
        "sd_mod"
        "rtsx_usb_sdmmc"
      ];
      kernelModules = [];
      luks.devices.cryptroot = {
        device = "/dev/disk/by-uuid/f85a37d0-02ef-497d-833d-2fb4288814ae";
        bypassWorkqueues = true;
      };
    };
    kernelModules = ["kvm-intel"];
    extraModprobeConfig = ''
      options iwlwifi power_save=0
      options iwlmvm power_scheme=1
    '';
    kernelParams = ["mem_sleep_default=deep" "video=eDP-1:d"];
    kernel.sysctl = {
      "vm.swappiness" = 180;
      "vm.page-cluster" = 0;
      "vm.watermark_boost_factor" = 0;
      "vm.watermark_scale_factor" = 125;
      "vm.dirty_background_bytes" = dirtyBackgroundBytes;
      "vm.dirty_bytes" = dirtyBytes;
      "vm.vfs_cache_pressure" = 50;
      "net.ipv4.ip_local_port_range" = "10240 65535";
      "net.ipv4.ip_local_reserved_ports" = "40000-44095";
      "net.core.rmem_default" = socketDefaultBufferBytes;
      "net.core.wmem_default" = socketDefaultBufferBytes;
      "net.core.netdev_max_backlog" = 16384;
      "net.ipv4.tcp_fastopen" = 3;
      "kernel.task_delayacct" = 1;
    };
    extraModulePackages = [];
    tmp.useTmpfs = true;
  };

  services.logind.settings.Login = {
    HandleLidSwitch = "ignore";
    HandleLidSwitchDocked = "ignore";
    HandleLidSwitchExternalPower = "ignore";
  };

  zramSwap = {
    enable = true;
    memoryPercent = 100;
  };

  security.pam.loginLimits = [
    {
      domain = "seyhan";
      type = "soft";
      item = "nofile";
      value = "65536";
    }
    {
      domain = "seyhan";
      type = "hard";
      item = "nofile";
      value = "524288";
    }
  ];

  systemd = {
    settings.Manager.DefaultLimitNOFILE = "65536:524288";
    tmpfiles.settings = {
      "10-intel-pstate"."/sys/devices/system/cpu/intel_pstate/hwp_dynamic_boost".w.argument = "1";
      "10-stella-metrics"."/run/stella-metrics".d = {
        mode = "0755";
        user = "root";
        group = "root";
      };
    };
    services = {
      stella-metrics-perf = {
        description = "Export GPU engine busy time and DRAM bandwidth from perf counters for unprivileged readers";
        wantedBy = ["multi-user.target"];
        after = ["systemd-tmpfiles-setup.service"];
        serviceConfig =
          metricsHardening
          // {
            RestartSec = 30;
            PrivateDevices = true;
            CapabilityBoundingSet = "CAP_PERFMON CAP_SYS_ADMIN";
            SystemCallFilter = ["@system-service" "perf_event_open"];
            ExecStart = getExe (pkgs.writeShellApplication {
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
                perf stat -a -x, -I 5000 -e "''${ev#,}" -- sleep infinity 2>&1 >/dev/null | awk -f ${perfProm}
              '';
            });
          };
      };
      hostmetrics-cpu = {
        description = "Export turbostat package C-states, busy frequency and power for unprivileged readers";
        wantedBy = ["multi-user.target"];
        after = ["systemd-tmpfiles-setup.service"];
        serviceConfig =
          metricsHardening
          // {
            RuntimeDirectory = "hostmetrics-cpu";
            RuntimeDirectoryMode = "0755";
            DevicePolicy = "closed";
            DeviceAllow = [
              "char-cpu/msr r"
              "/dev/cpu_dma_latency r"
            ];
            CapabilityBoundingSet = "CAP_SYS_RAWIO CAP_SYS_ADMIN CAP_DAC_READ_SEARCH";
            SystemCallFilter = ["@system-service" "perf_event_open"];
            ExecStart = getExe (pkgs.writeShellApplication {
              name = "hostmetrics-cpu";
              runtimeInputs = [pkgs.coreutils pkgs.gawk config.boot.kernelPackages.turbostat];
              text = ''
                out=/run/hostmetrics-cpu
                while :; do
                  if ! turbostat --quiet --Summary --interval 5 --num_iterations 1 --out "$out/turbostat.tmp"; then
                    sleep 5
                    continue
                  fi
                  echo "at $(date +%s)" >> "$out/turbostat.tmp"
                  mv "$out/turbostat.tmp" "$out/turbostat"
                  awk -F'\t' -f ${turbostatProm} "$out/turbostat" > /run/stella-metrics/cpu.prom.tmp
                  mv /run/stella-metrics/cpu.prom.tmp /run/stella-metrics/cpu.prom
                done
              '';
            });
          };
      };
      hostmetrics = {
        description = "Export root-only health counters (RAPL energy, NVMe SMART) for unprivileged readers";
        wantedBy = ["multi-user.target"];
        after = ["systemd-tmpfiles-setup.service"];
        serviceConfig =
          metricsHardening
          // {
            RuntimeDirectory = "hostmetrics";
            RuntimeDirectoryMode = "0755";
            DevicePolicy = "closed";
            DeviceAllow = ["char-nvme rw"];
            CapabilityBoundingSet = "CAP_SYS_RAWIO CAP_SYS_ADMIN CAP_DAC_READ_SEARCH";
            ExecStart = getExe (pkgs.writeShellApplication {
              name = "hostmetrics";
              runtimeInputs = [pkgs.coreutils pkgs.jq pkgs.smartmontools];
              text = ''
                out=/run/hostmetrics
                rapl_interval=1
                smart_every=60
                n=0
                while :; do
                  if [ $((n % smart_every)) -eq 0 ]; then
                    : > /run/stella-metrics/nvme.prom.tmp
                    for d in /dev/nvme[0-9]; do
                      [ -e "$d" ] || continue
                      smartctl --json=c --all "$d" > "$out/smart.json.tmp" || true
                      jq -r --arg d "''${d#/dev/}" -f ${nvmeProm} "$out/smart.json.tmp" >> /run/stella-metrics/nvme.prom.tmp || true
                      if [ "$d" = "/dev/nvme0" ]; then
                        mv "$out/smart.json.tmp" "$out/smart.json"
                      else
                        rm -f "$out/smart.json.tmp"
                      fi
                    done
                    mv /run/stella-metrics/nvme.prom.tmp /run/stella-metrics/nvme.prom
                  fi
                  : > /run/stella-metrics/rapl.prom.tmp
                  for z in /sys/class/powercap/intel-rapl:*; do
                    [ -r "$z/energy_uj" ] && [ -r "$z/name" ] || continue
                    read -r name < "$z/name"
                    read -r uj < "$z/energy_uj"
                    base="''${name%-[0-9]*}"
                    case "$base" in
                      package | core | uncore | dram | psys)
                        printf 'node_rapl_%s_joules_total{index="%s"} %d.%06d\n' "$base" "''${z##*:}" $((uj / 1000000)) $((uj % 1000000)) >> /run/stella-metrics/rapl.prom.tmp
                        ;;
                    esac
                  done
                  mv /run/stella-metrics/rapl.prom.tmp /run/stella-metrics/rapl.prom
                  printf -v line '%(%s)T' -1
                  for z in /sys/class/powercap/intel-rapl:0 /sys/class/powercap/intel-rapl:0:0 /sys/class/powercap/intel-rapl:0:1; do
                    [ -r "$z/energy_uj" ] && [ -r "$z/max_energy_range_uj" ] || continue
                    read -r uj < "$z/energy_uj"
                    read -r max_uj < "$z/max_energy_range_uj"
                    line="$line $uj $max_uj"
                  done
                  printf '%s\n' "$line" > "$out/rapl.tmp"
                  mv "$out/rapl.tmp" "$out/rapl"
                  n=$((n + 1))
                  sleep "$rapl_interval"
                done
              '';
            });
          };
      };
    };
  };

  fileSystems = {
    "/" = {
      device = "/dev/mapper/cryptroot";
      fsType = "ext4";
      options = [
        "noatime"
        "lazytime"
        "commit=30"
      ];
    };
    "/boot" = {
      device = "/dev/disk/by-label/NIXBOOT";
      fsType = "vfat";
    };
  };

  nix.settings.max-jobs = 4;

  networking.useDHCP = mkDefault true;
  nixpkgs.hostPlatform = mkDefault "x86_64-linux";
  hardware.cpu.intel.updateMicrocode = mkDefault config.hardware.enableRedistributableFirmware;
}
