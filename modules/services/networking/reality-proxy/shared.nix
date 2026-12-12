{
  config,
  lib,
}: let
  inherit (builtins) head;
  inherit (lib.lists) last;
  inherit (lib.strings) splitString;

  cfg = config.modules.services.realityProxy;

  secretDir = "/var/lib/sing-box/reality";
  fingerprint = "safari";
  flow = "xtls-rprx-vision";

  encryptedResolver = splitString "#" (head config.networking.nameservers);
  dotPort = 853;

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
            inherit name flow;
            uuid._secret = "${secrets}/users/${name}";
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

  mkClientProfile = {
    uuid,
    publicKey,
    shortId,
  }: {
    log.level = "warn";

    dns = {
      servers = [
        {
          type = "tls";
          tag = "remote";
          server = head encryptedResolver;
          server_port = dotPort;
          tls = {
            enabled = true;
            server_name = last encryptedResolver;
          };
          detour = "proxy";
        }
        {
          type = "local";
          tag = "bootstrap";
        }
      ];
      final = "remote";
    };

    inbounds = [
      {
        type = "tun";
        tag = "tun";
        address = ["172.19.0.1/30" "fdfe:dcba:9876::1/126"];
        auto_route = true;
        strict_route = true;
      }
    ];

    outbounds = [
      {
        type = "vless";
        tag = "proxy";
        server = cfg.endpoint;
        server_port = cfg.port;
        inherit uuid flow;
        domain_resolver = "bootstrap";
        tls = {
          enabled = true;
          server_name = cfg.camouflage;
          utls = {
            enabled = true;
            inherit fingerprint;
          };
          reality = {
            enabled = true;
            public_key = publicKey;
            short_id = shortId;
          };
        };
      }
      {
        type = "direct";
        tag = "direct";
      }
    ];

    route = {
      rules = [
        {action = "sniff";}
        {
          protocol = "dns";
          action = "hijack-dns";
        }
      ];
      final = "proxy";
      auto_detect_interface = true;
      default_domain_resolver = "remote";
    };
  };
in {
  inherit secretDir fingerprint mkSettings mkClientProfile;
  user = config.users.users.sing-box.name;
  group = config.users.groups.sing-box.name;
}
