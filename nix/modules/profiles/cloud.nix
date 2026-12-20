{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib.modules) mkDefault mkForce mkIf;
  inherit (lib.options) mkEnableOption;

  cfg = config.modules.profiles.cloud;
in {
  options.modules.profiles.cloud.enable = mkEnableOption "cloud virtual machine hardware defaults";

  config = mkIf cfg.enable {
    hardware.enableRedistributableFirmware = mkForce false;

    services = {
      fwupd.enable = mkForce false;
      smartd.enable = mkForce false;
      qemuGuest.enable = mkDefault true;
    };

    systemd.services.qemu-guest-agent.path = [pkgs.shadow];

    boot.initrd = {
      availableKernelModules = [
        "9p"
        "9pnet_virtio"
        "ata_piix"
        "uhci_hcd"
        "virtio_blk"
        "virtio_mmio"
        "virtio_net"
        "virtio_pci"
        "virtio_scsi"
        "xen_blkfront"
      ];
      kernelModules = [
        "nvme"
        "virtio_balloon"
        "virtio_console"
        "virtio_rng"
      ];
    };
  };
}
