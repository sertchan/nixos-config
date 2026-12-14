{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib.modules) mkIf;
  inherit (lib.options) mkEnableOption mkOption;
  inherit (lib.types) port;

  cfg = config.modules.services.realityProxy;
  site = cfg.ownSite;

  loopback = "127.0.0.1";
  plainPort = 80;
  anyIPv4 = "0.0.0.0";
  anyIPv6 = "[::]";

  page = pkgs.writeTextDir "index.html" ''
    <!DOCTYPE html>
    <html lang="tr">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>Seyhan</title>
    </head>
    <body>
    <h1>Seyhan</h1>
    </body>
    </html>
  '';
in {
  options.modules.services.realityProxy.ownSite = {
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
        message = "modules.services.realityProxy.ownSite.port is ${toString plainPort}, which the site already uses for the ACME challenge. Pick another port";
      }
    ];

    security.acme.acceptTerms = true;

    services.nginx = {
      enable = true;
      recommendedTlsSettings = true;
      recommendedOptimisation = true;
      virtualHosts.${cfg.endpoint} = {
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

    networking.firewall.allowedTCPPorts = [plainPort];
  };
}
