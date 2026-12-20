{
  config,
  lib,
  ...
}: let
  inherit (lib.lists) elem;
  inherit (lib.options) literalExpression mkEnableOption mkOption;
  inherit (lib.types) listOf str;

  sys = config.modules.system;
in {
  options.modules.system = {
    mainUser = mkOption {
      type = str;
      example = "seyhan";
      description = "Main login username used by core, desktop, home and service modules";
    };

    users = mkOption {
      type = listOf str;
      default = [sys.mainUser];
      defaultText = literalExpression "[config.modules.system.mainUser]";
      description = "Normal user accounts created on this host";
    };

    audio.enable = mkEnableOption "pipewire audio";
    bluetooth.enable = mkEnableOption "bluetooth";
  };

  config.assertions = [
    {
      assertion = elem sys.mainUser sys.users;
      message = "modules.system.mainUser (${sys.mainUser}) must appear in modules.system.users";
    }
  ];
}
