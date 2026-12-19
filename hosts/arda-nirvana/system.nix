{
  config,
  lib,
  modulesPath,
  ...
}: let
  inherit (lib.modules) mkDefault;

  mib = 1024 * 1024;
  dirtyBackgroundBytes = 64 * mib;
  dirtyBytes = 256 * mib;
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
    };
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

  systemd.tmpfiles.settings."10-intel-pstate"."/sys/devices/system/cpu/intel_pstate/hwp_dynamic_boost".w.argument = "1";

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

  modules.device = {
    cpuThermal.hwmonPath = "/sys/devices/platform/coretemp.0/hwmon";
    outputs = ''
      output "eDP-1" {
          off
          mode "1920x1080@60.001"
          scale 1.2
      }
      output "HDMI-A-1" {
          mode "1920x1080@74.973"
          transform "normal"
          position x=1280 y=0
      }
    '';
  };

  nixpkgs.hostPlatform = mkDefault "x86_64-linux";
  hardware.cpu.intel.updateMicrocode = mkDefault config.hardware.enableRedistributableFirmware;
}
