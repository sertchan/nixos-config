{
  config,
  lib,
  pkgs,
  rust,
  ...
}: let
  inherit (lib.meta) getExe getExe';
  inherit (lib.modules) mkIf;
  inherit (lib.strings) concatLines;

  cfg = config.modules.services.zapret;
  shared = import ./shared.nix {inherit config lib;};
  networkUnit = "zapret-network.service";

  selectFolder = rust.mkRustTool {
    inherit pkgs;
    name = "zapret-network-select";
    src = "networking/zapret/network-select.rs";
    env = {
      IP_BIN = getExe' pkgs.iproute2 "ip";
      NMCLI_BIN = getExe' pkgs.networkmanager "nmcli";
      ZAPRET_STATE_DIR = shared.stateDir;
      ZAPRET_NETWORKS_DIR = shared.networksDir;
      ZAPRET_CURRENT_DIR = shared.currentDir;
      ZAPRET_OFFLINE_NETWORK = shared.offlineNetwork;
      ZAPRET_ADDED_INDEX = shared.addedIndex;
      ZAPRET_NAME_FILE = shared.nameFile;
      ZAPRET_HOSTLISTS = concatLines shared.hostlistNames;
    };
  };

  followNetworkChange = rust.mkRustTool {
    inherit pkgs;
    name = "zapret-network-dispatcher";
    src = "networking/zapret/network-dispatcher.rs";
    env = {
      SYSTEMCTL_BIN = getExe' pkgs.systemd "systemctl";
      ZAPRET_CURRENT_DIR = shared.currentDir;
    };
  };
in
  mkIf cfg.enable {
    networking.networkmanager.dispatcherScripts = [
      {
        type = "basic";
        source = getExe followNetworkChange;
      }
    ];

    systemd.services = {
      zapret-network = {
        description = "Point zapret at the hostlist folder for the current network";
        after = ["NetworkManager.service"];
        startLimitIntervalSec = 0;
        serviceConfig =
          shared.helperHardening
          // {
            Type = "oneshot";
            ExecStart = getExe selectFolder;
          };
      };

      "nfqws2@default" = {
        wants = [networkUnit];
        after = [networkUnit];
      };
    };
  }
