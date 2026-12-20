{
  config,
  lib,
  ...
}: let
  inherit (lib.modules) mkIf;
  inherit (lib.options) mkEnableOption mkOption;
  inherit (lib.types) str;

  cfg = config.modules.services.secrets;
in {
  options.modules.services.secrets = {
    enable = mkEnableOption "declarative runtime secrets through sops-nix";

    ageKeyFile = mkOption {
      type = str;
      default = "/var/lib/sops-nix/key.txt";
      description = "Path to the age private key used to decrypt sops secrets at boot";
    };
  };

  config = mkIf cfg.enable {
    sops = {
      age.keyFile = cfg.ageKeyFile;
      gnupg.sshKeyPaths = [];
    };
  };
}
