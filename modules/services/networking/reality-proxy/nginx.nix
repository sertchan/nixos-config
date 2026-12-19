{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib.modules) mkIf mkRenamedOptionModule;
  inherit (lib.options) mkEnableOption mkOption;
  inherit (lib.types) port;

  cfg = config.modules.services.realityProxy;
  site = cfg.website;
  prefix = ["modules" "services" "realityProxy"];

  loopback = "127.0.0.1";
  plainPort = 80;
  anyIPv4 = "0.0.0.0";
  anyIPv6 = "[::]";

  fontFile = "comic-neue-bold.woff2";

  page = pkgs.runCommand "reality-website" {nativeBuildInputs = [pkgs.woff2];} ''
    mkdir $out
    cp ${./site/index.html} $out/index.html
    cp ${pkgs.comic-neue}/share/fonts/truetype/ComicNeue-Bold.ttf font.ttf
    woff2_compress font.ttf
    cp font.woff2 $out/${fontFile}
  '';
in {
  imports = map (option: mkRenamedOptionModule (prefix ++ ["ownSite" option]) (prefix ++ ["website" option])) ["enable" "port"];

  options.modules.services.realityProxy.website = {
    enable = mkEnableOption ''
      a small site of this machine for modules.services.realityProxy.endpoint, so
      clients whose camouflage is the endpoint borrow a handshake whose name,
      address and certificate agree

      nginx serves the site with a certificate from Let's Encrypt on a loopback
      port for Reality and on port 80 for the ACME challenge and a redirect to
      HTTPS. Port 80 must reach this machine from the internet
    '';

    port = mkOption {
      type = port;
      default = 8443;
      description = "Loopback port where the site answers TLS for Reality";
    };
  };

  config = mkIf (cfg.enable && site.enable) {
    assertions = [
      {
        assertion = site.port != plainPort;
        message = "modules.services.realityProxy.website.port is ${toString plainPort}, which the site already uses for the ACME challenge. Pick another port";
      }
    ];

    security.acme.acceptTerms = true;

    services.nginx = {
      enable = true;
      recommendedTlsSettings = true;
      recommendedOptimisation = true;
      virtualHosts = {
        "_" = {
          default = true;
          listen = [
            {
              addr = anyIPv4;
              port = plainPort;
            }
            {
              addr = anyIPv6;
              port = plainPort;
            }
          ];
          locations."/".return = "444";
        };
        ${cfg.endpoint} = {
          enableACME = true;
          forceSSL = true;
          http2 = true;
          root = page;
          listen = [
            {
              addr = anyIPv4;
              port = plainPort;
            }
            {
              addr = anyIPv6;
              port = plainPort;
            }
            {
              addr = loopback;
              inherit (site) port;
              ssl = true;
            }
          ];
        };
      };
    };

    networking.firewall.allowedTCPPorts = [plainPort];
  };
}
