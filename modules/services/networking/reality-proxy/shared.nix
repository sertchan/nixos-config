{config}: let
  cfg = config.modules.services.realityProxy;

  secretDir = "/var/lib/sing-box/reality";

  mkSettings = {
    secrets,
    users,
  }: {
    log = {
      level = "warn";
      timestamp = false;
    };

    dns.servers = [
      {
        type = "local";
        tag = "system";
      }
    ];

    inbounds = [
      {
        type = "vless";
        tag = "reality";
        listen = "::";
        listen_port = cfg.port;
        users =
          map (name: {
            inherit name;
            uuid._secret = "${secrets}/users/${name}";
            flow = "xtls-rprx-vision";
          })
          users;
        tls = {
          enabled = true;
          server_name = cfg.camouflage;
          reality = {
            enabled = true;
            handshake = {
              server = cfg.camouflage;
              server_port = 443;
            };
            private_key._secret = "${secrets}/private_key";
            short_id = [{_secret = "${secrets}/short_id";}];
          };
        };
      }
    ];

    outbounds = [
      {
        type = "direct";
        tag = "direct";
      }
    ];

    route = {
      final = "direct";
      default_domain_resolver = "system";
      rules = [
        {action = "resolve";}
        {
          ip_is_private = true;
          action = "reject";
        }
      ];
    };
  };
in {
  inherit secretDir mkSettings;
  user = config.users.users.sing-box.name;
  group = config.users.groups.sing-box.name;
}
