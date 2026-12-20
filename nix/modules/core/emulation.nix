{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib.lists) filter;
  inherit (lib.modules) mkIf;
  inherit (lib.options) literalExpression mkEnableOption mkOption;
  inherit (lib.types) listOf str;

  cfg = config.modules.system.emulation;
in {
  options.modules.system.emulation = {
    enable = mkEnableOption "cross-architecture binfmt emulation for foreign Nix builds";

    systems = mkOption {
      type = listOf str;
      default = filter (system: system != pkgs.stdenv.hostPlatform.system) [
        "x86_64-linux"
        "aarch64-linux"
      ];
      defaultText = literalExpression ''filter (system: system != pkgs.stdenv.hostPlatform.system) ["x86_64-linux" "aarch64-linux"]'';
      description = "Foreign Linux platforms emulated through binfmt";
    };
  };

  config = mkIf cfg.enable {
    boot.binfmt = {
      emulatedSystems = cfg.systems;
      preferStaticEmulators = true;
    };

    nix.settings.extra-sandbox-paths = ["/run/binfmt"];
  };
}
