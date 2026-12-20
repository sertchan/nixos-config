{
  config,
  lib,
  modulesPath,
  ...
}: let
  inherit (lib.modules) mkDefault;

  ignoreLid = "ignore";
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
        allowDiscards = true;
        bypassWorkqueues = true;
      };
    };
    kernelModules = ["kvm-intel"];
    kernelParams = ["mem_sleep_default=deep" "video=eDP-1:d"];
    tmp = {
      useTmpfs = true;
      tmpfsHugeMemoryPages = "within_size";
    };
  };

  services = {
    fwupd = {
      enable = true;
      daemonSettings.EspLocation = config.boot.loader.efi.efiSysMountPoint;
    };

    logind.settings.Login = {
      HandleLidSwitch = ignoreLid;
      HandleLidSwitchDocked = ignoreLid;
      HandleLidSwitchExternalPower = ignoreLid;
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
      options = [
        "fmask=0077"
        "dmask=0077"
      ];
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

  hardware.cpu.intel.updateMicrocode = mkDefault config.hardware.enableRedistributableFirmware;
}
