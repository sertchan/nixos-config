{
  config,
  lib,
}: let
  inherit (builtins) attrValues head;
  inherit (lib.attrsets) filterAttrs mapAttrsToList;
  inherit (lib.lists) filter imap0 last sort unique;
  inherit (lib.strings) splitString;

  cfg = config.modules.services.realityProxy;

  secretDir = "/var/lib/sing-box/reality";
  flow = "xtls-rprx-vision";
  loopback = "127.0.0.1";
  firstInnerPort = 44300;
  sniffedProtocols = ["tls"];

  encryptedResolver = splitString "#" (head config.networking.nameservers);
  dotPort = 853;

  camouflagesOf = users: sort (a: b: a < b) (unique (map (user: user.camouflage) (attrValues users)));

  innerInbounds = users:
    imap0 (index: camouflage: {
      inherit camouflage;
      tag = "reality-${camouflage}";
      port = firstInnerPort + index;
    }) (camouflagesOf users);

  toInner = inner: {
    action = "route";
    outbound = "direct";
    override_address = loopback;
    override_port = inner.port;
  };

  mkSettings = {
    secrets,
    users,
  }: let
    inners = innerInbounds users;
  in {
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

    inbounds =
      [
        {
          type = "direct";
          tag = "front";
          listen = "::";
          listen_port = cfg.port;
        }
      ]
      ++ map (inner: {
        type = "vless";
        inherit (inner) tag;
        listen = loopback;
        listen_port = inner.port;
        users =
          mapAttrsToList (name: _: {
            inherit name flow;
            uuid._secret = "${secrets}/users/${name}";
          })
          (filterAttrs (_: user: user.camouflage == inner.camouflage) users);
        tls = {
          enabled = true;
          server_name = inner.camouflage;
          reality = {
            enabled = true;
            handshake = {
              server = inner.camouflage;
              server_port = 443;
            };
            private_key._secret = "${secrets}/private_key";
            short_id = [{_secret = "${secrets}/short_id";}];
          };
        };
      })
      inners;

    outbounds = [
      {
        type = "direct";
        tag = "direct";
      }
    ];

    route = {
      final = "direct";
      default_domain_resolver = "system";
      rules =
        [
          {
            inbound = ["front"];
            action = "sniff";
            sniffer = sniffedProtocols;
          }
        ]
        ++ map (inner:
          {
            inbound = ["front"];
            domain = [inner.camouflage];
          }
          // toInner inner)
        inners
        ++ [
          ({inbound = ["front"];} // toInner (head (filter (inner: inner.camouflage == cfg.probeCamouflage) inners)))
          {action = "resolve";}
          {
            ip_is_private = true;
            action = "reject";
          }
        ];
    };
  };

  mkClientProfile = {
    camouflage,
    fingerprint,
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
        uuid = "";
        inherit flow;
        domain_resolver = "bootstrap";
        tls = {
          enabled = true;
          server_name = camouflage;
          utls = {
            enabled = true;
            inherit fingerprint;
          };
          reality = {
            enabled = true;
            public_key = "";
            short_id = "";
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

  fillProfile = ''.[$name] | .outbounds[0].uuid = $uuid | .outbounds[0].tls.reality.public_key = $public_key | .outbounds[0].tls.reality.short_id = $short_id'';
in {
  inherit secretDir mkSettings mkClientProfile fillProfile;
  user = config.users.users.sing-box.name;
  group = config.users.groups.sing-box.name;
}
