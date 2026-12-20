{
  config,
  inputs ? {},
  lib,
  ...
}: let
  inherit (lib.modules) mkIf;
  inherit (lib.options) mkOption;
  inherit (lib.trivial) importTOML;
  inherit (lib.types) attrsOf enum nullOr str submodule;

  entryType = submodule {
    options = {
      arch = mkOption {
        type = enum [
          "x86_64-linux"
          "aarch64-linux"
        ];
        description = "Target architecture for the machine";
      };

      role = mkOption {
        type = enum [
          "workstation"
          "server"
          "handheld"
        ];
        default = "workstation";
        description = "Primary role of the machine";
      };

      location = mkOption {
        type = enum [
          "home"
          "cloud"
          "roaming"
        ];
        default = "home";
        description = "Network location of the machine";
      };

      ipv4 = mkOption {
        type = nullOr str;
        default = null;
        description = "Static IPv4 address if the machine has one";
      };

      ipv6 = mkOption {
        type = nullOr str;
        default = null;
        description = "Static IPv6 address if the machine has one";
      };

      tailnetIp = mkOption {
        type = nullOr str;
        default = null;
        description = "Overlay mesh IP address if the machine joins a tailnet";
      };

      wakeOnLan = mkOption {
        type = nullOr str;
        default = null;
        description = "Network interface name for Wake-on-LAN, or null when disabled";
      };
    };
  };

  selfEntry = config.modules.fleet.${config.networking.hostName} or {};
  wakeOnLan = selfEntry.wakeOnLan or null;
in {
  options.modules.fleet = mkOption {
    type = attrsOf entryType;
    default = {};
    description = "Shared static inventory of machines loaded from nix/systems/fleet.toml";
  };

  config = {
    modules.fleet = mkIf (inputs ? self) (importTOML "${inputs.self}/nix/systems/fleet.toml");

    networking = mkIf (wakeOnLan != null) {
      interfaces.${wakeOnLan}.wakeOnLan.enable = true;
      firewall.allowedUDPPorts = [9];
    };
  };
}
