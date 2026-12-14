{
  config,
  lib,
  pkgs,
  utils,
  ...
}: let
  inherit (lib.modules) mkIf;
  inherit (lib.options) mkEnableOption mkOption;
  inherit (lib.types) ints str;

  cfg = config.modules.services.uploadShaper;

  device = "sys-subsystem-net-devices-${utils.escapeSystemdPath cfg.interface}.device";
  tc = "${pkgs.iproute2}/bin/tc";
in {
  options.modules.services.uploadShaper = {
    enable = mkEnableOption ''
      CAKE on the uplink interface, shaped just below the line's upload rate

      The queue then forms on this machine, where CAKE keeps flows apart and
      drops early, instead of in the router, which drops late and in bursts
    '';

    interface = mkOption {
      type = str;
      example = "enp6s0";
      description = "Interface whose outgoing traffic is shaped";
    };

    uploadMbit = mkOption {
      type = ints.positive;
      example = 18;
      description = "Shaped rate in Mbit/s, set at or a little below the measured upload of the line";
    };
  };

  config = mkIf cfg.enable {
    boot.kernelModules = ["sch_cake"];

    systemd.services.upload-shaper = {
      description = "Shape uploads on ${cfg.interface} with CAKE";
      bindsTo = [device];
      after = [device];
      wantedBy = [device "multi-user.target"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${tc} qdisc replace dev ${cfg.interface} root cake bandwidth ${toString cfg.uploadMbit}mbit besteffort";
        ExecStop = "-${tc} qdisc del dev ${cfg.interface} root";
        AmbientCapabilities = ["CAP_NET_ADMIN"];
        CapabilityBoundingSet = ["CAP_NET_ADMIN"];
        DynamicUser = true;
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateTmp = true;
        ProtectClock = true;
        ProtectControlGroups = true;
        ProtectHome = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelTunables = true;
        ProtectSystem = "strict";
        RestrictAddressFamilies = ["AF_NETLINK"];
        RestrictNamespaces = true;
        RestrictRealtime = true;
        SystemCallArchitectures = "native";
      };
    };
  };
}
