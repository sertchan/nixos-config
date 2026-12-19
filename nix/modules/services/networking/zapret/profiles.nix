{
  config,
  lib,
  ...
}: let
  inherit (builtins) listToAttrs;
  inherit (lib.modules) mkIf;

  cfg = config.modules.services.zapret;
  shared = import ./shared.nix {inherit config lib;};

  inherit (shared) fakeTtlOptions;

  mkProfiles = protocol: parameters:
    listToAttrs (map (family: let
      name = "${protocol}-${family}";
    in {
      inherit name;
      value = {
        parameters =
          ["--filter-l3=${family}"]
          ++ parameters fakeTtlOptions.${family};

        hosts.autodetect = {
          enable = true;
          file = "${shared.currentDir}/${name}.txt";
        };
      };
    }) ["ipv4" "ipv6"]);
in
  mkIf cfg.enable {
    services.zapret2.profiles =
      (mkProfiles "http" (ttlOptions: [
        "--filter-tcp=80"
        "--payload=http_req"
        "--lua-desync=fake:blob=fake_default_http:tcp_md5:${ttlOptions}"
      ]))
      // (mkProfiles "https" (ttlOptions: [
        "--filter-tcp=443"
        "--payload=tls_client_hello"
        "--lua-desync=connection_fake:tcp_md5:${ttlOptions}"
      ]));
  }
