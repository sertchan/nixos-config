{
  config,
  lib,
  modulesPath,
  pkgs,
  ...
}: let
  inherit (lib.modules) mkDefault;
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
      luks.devices.cryptroot.device = "/dev/disk/by-uuid/f85a37d0-02ef-497d-833d-2fb4288814ae";
    };
    kernelModules = ["kvm-intel"];
    kernelParams = ["mem_sleep_default=deep" "video=eDP-1:d"];
    kernel.sysctl = {
      "vm.swappiness" = 180;
      "vm.page-cluster" = 0;
      "vm.watermark_boost_factor" = 0;
      "vm.watermark_scale_factor" = 125;
      "net.ipv4.ip_local_port_range" = "10240 65535";
      "net.core.netdev_max_backlog" = 16384;
      "net.ipv4.tcp_fastopen" = 3;
    };
    extraModulePackages = [];
    tmp.useTmpfs = true;
  };

  services.thermald.enable = true;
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
    tmpfiles.settings."10-intel-pstate"."/sys/devices/system/cpu/intel_pstate/hwp_dynamic_boost".w.argument = "1";
    services.hostmetrics-cpu = {
      description = "Export turbostat package C-states, busy frequency and power for unprivileged readers";
      wantedBy = ["multi-user.target"];
      path = [pkgs.coreutils config.boot.kernelPackages.turbostat];
      serviceConfig = {
        RuntimeDirectory = "hostmetrics-cpu";
        RuntimeDirectoryMode = "0755";
        UMask = "0022";
        Nice = 19;
        IOSchedulingClass = "idle";
        Restart = "always";
        ExecStart = pkgs.writeShellScript "hostmetrics-cpu" ''
          out=/run/hostmetrics-cpu
          columns=Busy%,Bzy_MHz,PkgTmp,PkgWatt,CorWatt,GFXWatt,Pkg%pc2,Pkg%pc6,Pkg%pc8,Pkg%pc10
          while :; do
            turbostat --quiet --Summary --show "$columns" --interval 5 --num_iterations 1 > $out/turbostat.tmp 2>/dev/null
            echo "at $(date +%s)" >> $out/turbostat.tmp
            mv $out/turbostat.tmp $out/turbostat
          done
        '';
      };
    };
    services.hostmetrics = {
      description = "Export root-only health counters (RAPL energy, NVMe SMART) for unprivileged readers";
      wantedBy = ["multi-user.target"];
      path = [pkgs.coreutils pkgs.smartmontools];
      serviceConfig = {
        RuntimeDirectory = "hostmetrics";
        RuntimeDirectoryMode = "0755";
        UMask = "0022";
        Nice = 19;
        IOSchedulingClass = "idle";
        Restart = "always";
        ExecStart = pkgs.writeShellScript "hostmetrics" ''
          out=/run/hostmetrics
          rapl_interval=1
          smart_every=900
          n=0
          while :; do
            if [ $((n % smart_every)) -eq 0 ]; then
              smartctl --json=c --all /dev/nvme0 > $out/smart.json.tmp || true
              mv $out/smart.json.tmp $out/smart.json
            fi
            line="$(date +%s)"
            for z in /sys/class/powercap/intel-rapl:0 /sys/class/powercap/intel-rapl:0:0 /sys/class/powercap/intel-rapl:0:1; do
              line="$line $(cat $z/energy_uj) $(cat $z/max_energy_range_uj)"
            done
            echo "$line" > $out/rapl.tmp
            mv $out/rapl.tmp $out/rapl
            n=$((n + 1))
            sleep $rapl_interval
          done
        '';
      };
    };
  };

  fileSystems = {
    "/" = {
      device = "/dev/mapper/cryptroot";
      fsType = "ext4";
    };
    "/boot" = {
      device = "/dev/disk/by-label/NIXBOOT";
      fsType = "vfat";
    };
  };

  networking.useDHCP = mkDefault true;
  nixpkgs.hostPlatform = mkDefault "x86_64-linux";
  hardware.cpu.intel.updateMicrocode = mkDefault config.hardware.enableRedistributableFirmware;
}
