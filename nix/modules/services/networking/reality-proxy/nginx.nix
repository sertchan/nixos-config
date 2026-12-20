{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (builtins) readFile replaceStrings;
  inherit (lib.modules) mkIf mkRenamedOptionModule;
  inherit (lib.options) literalExpression mkEnableOption mkOption;
  inherit (lib.strings) escapeXML;
  inherit (lib.types) port str;

  cfg = config.modules.services.realityProxy;
  site = cfg.website;
  prefix = ["modules" "services" "realityProxy"];

  loopback = "127.0.0.1";
  plainPort = 80;
  anyIPv4 = "0.0.0.0";
  anyIPv6 = "[::]";
  plainListen = [
    {
      addr = anyIPv4;
      port = plainPort;
    }
    {
      addr = anyIPv6;
      port = plainPort;
    }
  ];

  fontFile = "comic-neue-bold.woff2";

  indexHtml = pkgs.writeText "index.html" (replaceStrings ["@title@"] [(escapeXML site.title)] (readFile ./site/index.html));

  page = pkgs.runCommand "reality-website" {nativeBuildInputs = [pkgs.woff2];} ''
    mkdir $out
    cp ${indexHtml} $out/index.html
    cp ${pkgs.comic-neue}/share/fonts/truetype/ComicNeue-Bold.ttf font.ttf
    woff2_compress font.ttf
    cp font.woff2 $out/${fontFile}
  '';
in {
  imports = map (option: mkRenamedOptionModule (prefix ++ ["ownSite" option]) (prefix ++ ["website" option])) ["enable" "port"];

  options.modules.services.realityProxy.website = {
    enable = mkEnableOption "local nginx fallback site for realityProxy.endpoint with Let's Encrypt (needs port 80 reachable)";

    port = mkOption {
      type = port;
      default = 8443;
      description = "Loopback TLS port for the fallback site";
    };

    title = mkOption {
      type = str;
      default = cfg.endpoint;
      defaultText = literalExpression "config.modules.services.realityProxy.endpoint";
      example = "example";
      description = "Page title and window header shown on the fallback site";
    };
  };

  config = mkIf (cfg.enable && site.enable) {
    assertions = [
      {
        assertion = site.port != plainPort;
        message = "realityProxy.website.port cannot be ${toString plainPort} because port 80 is used for ACME";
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
          listen = plainListen;
          locations."/".return = "444";
        };
        ${cfg.endpoint} = {
          enableACME = true;
          forceSSL = true;
          http2 = true;
          root = page;
          listen =
            plainListen
            ++ [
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
