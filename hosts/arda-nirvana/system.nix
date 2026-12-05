{
  config,
  lib,
  modulesPath,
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
    kernelParams = ["mem_sleep_default=deep" "video=eDP-1:d" "consoleblank=120"];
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
