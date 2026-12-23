{
  config,
  lib,
  ...
}: let
  inherit (lib.attrsets) filterAttrs mapAttrs' nameValuePair;
  inherit (lib.modules) mkIf;

  cfg = config.modules.services.realityProxy;
  shared = import ./shared.nix {inherit config lib;};

  proxied = filterAttrs (_: fwd: fwd.proxyPort != null) cfg.localForwards;
in {
  config = mkIf (cfg.enable && proxied != {}) {
    services.nginx = {
      enable = true;
      virtualHosts =
        mapAttrs' (name: fwd: let
          origin = "http://${fwd.targetAddress}:${toString fwd.targetPort}";
        in
          nameValuePair "forward-${name}" {
            serverName = "_";
            listen = [
              {
                addr = shared.loopback;
                port = fwd.proxyPort;
              }
            ];
            locations."/" = {
              proxyPass = origin;
              extraConfig = ''
                client_max_body_size 0;
                proxy_read_timeout 300s;
                proxy_request_buffering off;
                proxy_set_header Host ${fwd.targetAddress};
                proxy_redirect http://${fwd.targetAddress}/ http://$host/;
              '';
            };
          })
        proxied;
    };
  };
}
