{
  config,
  lib,
  ...
}: let
  inherit (lib.modules) mkDefault mkIf;
  inherit (lib.options) literalExpression mkEnableOption mkOption;
  inherit (lib.types) str;

  cfg = config.modules.services.stella;

  mib = 1024 * 1024;
  dirtyBackgroundBytes = 64 * mib;
  dirtyBytes = 256 * mib;
  socketDefaultBufferBytes = mib;
  nofileSoft = "65536";
  nofileHard = "524288";

  zramMemoryTuning = {
    "vm.swappiness" = mkDefault 180;
    "vm.page-cluster" = mkDefault 0;
    "vm.watermark_boost_factor" = mkDefault 0;
    "vm.watermark_scale_factor" = mkDefault 125;
    "vm.dirty_background_bytes" = mkDefault dirtyBackgroundBytes;
    "vm.dirty_bytes" = mkDefault dirtyBytes;
    "vm.vfs_cache_pressure" = mkDefault 50;
  };

  scanSocketTuning = {
    "net.ipv4.ip_local_port_range" = "10240 65535";
    "net.ipv4.ip_local_reserved_ports" = "40000-44095";
    "net.core.rmem_default" = socketDefaultBufferBytes;
    "net.core.wmem_default" = socketDefaultBufferBytes;
    "net.core.netdev_max_backlog" = 16384;
    "kernel.task_delayacct" = 1;
  };
in {
  options.modules.services.stella = {
    enable = mkEnableOption ''
      host tuning, file descriptor limits, hardware telemetry and DPI tagging for Stella scans

      Enables Stella hardware metric exporters by default and pairs with
      modules.services.zapret when both are active
    '';

    user = mkOption {
      type = str;
      default = config.modules.system.mainUser;
      defaultText = literalExpression "config.modules.system.mainUser";
      description = "User account that runs Stella scans and receives elevated file descriptor limits and DPI group membership";
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = config.users.users ? ${cfg.user};
        message = "modules.services.stella.user names ${cfg.user}, which is not a user. Set it to an existing user";
      }
    ];

    boot.kernel.sysctl = zramMemoryTuning // scanSocketTuning;

    zramSwap = {
      enable = mkDefault true;
      memoryPercent = mkDefault 100;
    };

    security.pam.loginLimits = [
      {
        domain = cfg.user;
        type = "soft";
        item = "nofile";
        value = nofileSoft;
      }
      {
        domain = cfg.user;
        type = "hard";
        item = "nofile";
        value = nofileHard;
      }
    ];

    systemd.settings.Manager.DefaultLimitNOFILE = "${nofileSoft}:${nofileHard}";
  };
}
