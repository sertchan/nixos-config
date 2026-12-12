{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (builtins) readFile;
  inherit (lib.meta) getExe;
  inherit (lib.modules) mkIf;

  cfg = config.modules.services.realityProxy;
  shared = import ./shared.nix {inherit config lib;};

  profileTemplate = (pkgs.formats.json {}).generate "reality-client.json" (shared.mkClientProfile {
    uuid = "@UUID@";
    publicKey = "@PUBLIC_KEY@";
    shortId = "@SHORT_ID@";
  });

  respond = pkgs.writeShellApplication {
    name = "reality-profile-response";
    runtimeInputs = [pkgs.coreutils];
    text = readFile ./profile-response.sh;
  };

  printLink = pkgs.writeShellApplication {
    name = "reality-link";
    runtimeInputs = with pkgs; [coreutils gawk gnused iproute2 jq nftables qrencode socat];
    text =
      ''
        dir=${shared.secretDir}
        template=${profileTemplate}
        respond=${getExe respond}
      ''
      + readFile ./reality-link.sh;
  };
in
  mkIf cfg.enable {
    environment.systemPackages = [printLink];
  }
