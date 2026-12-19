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
    enable = mkEnableOption "Wireshark packet capture with non-root capture group access";

    users = mkOption {
      type = listOf str;
      default = [];
      description = "User accounts added to the wireshark group for unprivileged packet capture";
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = all (user: config.users.users ? ${user}) cfg.users;
        message = "modules.services.wireshark.users names a user that does not exist. Set it to existing user names";
      }
    ];

    programs.wireshark = {
      enable = true;
      package = pkgs.wireshark;
    };

    users.users = genAttrs cfg.users (_: {extraGroups = ["wireshark"];});
  };
}
