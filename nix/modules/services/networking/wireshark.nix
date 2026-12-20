{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib.attrsets) genAttrs;
  inherit (lib.lists) all;
  inherit (lib.modules) mkIf;
  inherit (lib.options) mkEnableOption mkOption;
  inherit (lib.types) listOf str;

  cfg = config.modules.services.wireshark;
in {
  options.modules.services.wireshark = {
    enable = mkEnableOption "wireshark and dumpcap group access";

    users = mkOption {
      type = listOf str;
      default = [];
      description = "Users added to the wireshark group";
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = all (user: config.users.users ? ${user}) cfg.users;
        message = "modules.services.wireshark.users contains a user that does not exist";
      }
    ];

    programs.wireshark = {
      enable = true;
      package = pkgs.wireshark;
    };

    users.users = genAttrs cfg.users (_: {extraGroups = ["wireshark"];});
  };
}
