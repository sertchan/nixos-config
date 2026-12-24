{
  config,
  lib,
}: let
  inherit (builtins) attrNames attrValues elem head length replaceStrings;
  inherit (lib.attrsets) filterAttrs mapAttrsToList optionalAttrs;
  inherit (lib.lists) concatMap filter imap0 optionals sort unique;
  inherit (lib.strings) toLower;

  cfg = config.modules.services.realityProxy;

  secretDir = "/var/lib/sing-box/reality";
  anyAddress = "::";
  anyIPv6 = "::/0";
  loopback = "127.0.0.1";
  firstInnerPort = 44300;
  sniffedProtocols = ["tls"];
  replayWindow = "1m";
  handshakeResolverTag = "handshake";
  servicePort = 10443;
  fakeTag = "fakeip";
  fakeIPv4 = "198.18.0.0/15";
  fakeIPv6 = "fc00::/18";
  httpsPort = 443;
  blockCheckTimeout = "3s";
  muxLinks = 4;
  muxStreamsBeforeNewLink = 2;
  keepAliveIdle = "45s";
  keepAliveInterval = "15s";
  dnsSniffTimeout = "50ms";
  inherit (cfg) addressStrategy;
  onlyIPv4 = addressStrategy == "ipv4_only";

  forwardHostnames = concatMap (fwd: fwd.hostnames) (attrValues cfg.localForwards);

  dnsPort = 53;
  httpPort = 80;
  tunnelResolver = "10.53.0.53";
  firstDeviceOctet = 10;

  deviceAddress = index: "127.0.0.${toString (firstDeviceOctet + index)}";
  deviceHost = name: replaceStrings [" " "."] ["-" "-"] (toLower name);
  deviceTag = index: "device-${toString index}";

  snisOf = users: sort (a: b: a < b) (unique (map (user: user.sni) (attrValues users)));

  realityInbounds = users: let
    snis = snisOf users;
    fronted = length snis > 1;
  in {
    inherit fronted;
    list =
      imap0 (index: sni: {
        inherit sni;
        tag = "reality-${sni}";
        listen =
          if fronted
          then loopback
          else anyAddress;
        port =
          if fronted
          then firstInnerPort + index
          else servicePort;
      })
      snis;
  };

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
    reality = realityInbounds users;
    devices = attrNames users;
    inners = reality.list;

    forwardRules = concatMap (name: let
      fwd = cfg.localForwards.${name};
      allowedUsers = filter (user: elem name users.${user}.allowedForwards) devices;
      target = {
        network = "tcp";
        action = "route";
        outbound = "direct";
        override_address = fwd.targetAddress;
        override_port = fwd.targetPort;
      };
      baseRules =
        [
          (target
            // {
              ip_cidr = ["${fwd.address}/32"];
              port = [fwd.tunnelPort];
            })
        ]
        ++ optionals (fwd.hostnames != []) [
          (target
            // {
              domain = fwd.hostnames;
              port = [httpPort];
            }
            // optionalAttrs (fwd.proxyPort != null) {
              override_address = loopback;
              override_port = fwd.proxyPort;
            })
        ];
    in
      if fwd.restricted
      then optionals (allowedUsers != []) (map (rule: rule // {auth_user = allowedUsers;}) baseRules)
      else baseRules) (attrNames cfg.localForwards);

    frontRules =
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
          domain = [inner.sni];
        }
        // toInner inner)
      inners
      ++ [({inbound = ["front"];} // toInner (head (filter (inner: inner.sni == cfg.defaultSni) inners)))];
  in {
    log = {
      level = "warn";
      timestamp = false;
    };

    dns = {
      servers =
        [
          {
            type = "local";
            tag = "system";
          }
          {
            type = "udp";
            tag = handshakeResolverTag;
            server = cfg.handshakeResolver.address;
            server_port = cfg.handshakeResolver.port;
          }
        ]
        ++ imap0 (index: _: {
          type = "udp";
          tag = deviceTag index;
          server = cfg.clientResolver.address;
          server_port = cfg.clientResolver.port;
          inet4_bind_address = deviceAddress index;
        })
        devices;
      rules =
        concatMap (fwd:
          optionals (fwd.hostnames != []) [
            {
              domain = fwd.hostnames;
              query_type = ["A"];
              action = "predefined";
              answer = map (hostname: "${hostname}. IN A ${fwd.address}") fwd.hostnames;
            }
          ])
        (attrValues cfg.localForwards)
        ++ optionals (forwardHostnames != []) [
          {
            domain = forwardHostnames;
            action = "predefined";
            rcode = "NOERROR";
          }
        ]
        ++ optionals (cfg.nxdomainSuffixes != []) [
          {
            domain_suffix = cfg.nxdomainSuffixes;
            action = "predefined";
            rcode = "NXDOMAIN";
          }
        ]
        ++ imap0 (index: name: {
          auth_user = [name];
          server = deviceTag index;
        })
        devices;
      final = "system";
      strategy = addressStrategy;
      disable_cache = true;
    };
    inbounds =
      optionals reality.fronted [
        {
          type = "direct";
          tag = "front";
          listen = anyAddress;
          listen_port = servicePort;
          tcp_fast_open = true;
          tcp_keep_alive = keepAliveIdle;
          tcp_keep_alive_interval = keepAliveInterval;
        }
      ]
      ++ map (inner: {
        type = "vless";
        inherit (inner) tag listen;
        listen_port = inner.port;
        tcp_fast_open = !reality.fronted;
        tcp_keep_alive = keepAliveIdle;
        tcp_keep_alive_interval = keepAliveInterval;
        multiplex = {
          enabled = true;
          padding = true;
        };
        users =
          mapAttrsToList (name: _: {
            inherit name;
            uuid._secret = "${secrets}/users/${name}";
          })
          (filterAttrs (_: user: user.sni == inner.sni) users);
        tls = {
          enabled = true;
          server_name = inner.sni;
          reality = {
            enabled = true;
            handshake =
              if cfg.website.enable && inner.sni == cfg.endpoint
              then {
                server = loopback;
                server_port = cfg.website.port;
              }
              else {
                server = inner.sni;
                server_port = 443;
                domain_resolver = handshakeResolverTag;
              };
            private_key._secret = "${secrets}/private_key";
            short_id = [{_secret = "${secrets}/short_id";}];
            max_time_difference = replayWindow;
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
        optionals reality.fronted frontRules
        ++ [
          {
            port = [dnsPort];
            action = "hijack-dns";
          }
        ]
        ++ forwardRules
        ++ imap0 (index: name: {
          auth_user = [name];
          action = "resolve";
          server = deviceTag index;
          strategy = addressStrategy;
        })
        devices
        ++ optionals onlyIPv4 [
          {
            ip_cidr = [anyIPv6];
            action = "reject";
          }
        ]
        ++ [
          {
            ip_is_private = true;
            action = "reject";
          }
        ];
    };
  };

  mkClientProfile = {
    sni,
    fingerprint,
  }: {
    log.level = "warn";

    dns = {
      servers = [
        {
          type = "tcp";
          tag = "remote";
          server = tunnelResolver;
          server_port = dnsPort;
          detour = "proxy";
        }
        {
          type = "local";
          tag = "bootstrap";
        }
        {
          type = "fakeip";
          tag = fakeTag;
          inet4_range = fakeIPv4;
          inet6_range = fakeIPv6;
        }
      ];
      rules = [
        {
          query_type = ["HTTPS" "SVCB"] ++ optionals onlyIPv4 ["AAAA"];
          action = "predefined";
          rcode = "NOERROR";
        }
        {
          query_type = ["A" "AAAA"];
          action = "evaluate";
          server = "remote";
          timeout = blockCheckTimeout;
        }
        {
          match_response = true;
          response_rcode = "NXDOMAIN";
          action = "respond";
        }
        {
          query_type = ["A" "AAAA"];
          server = fakeTag;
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
        tcp_fast_open = true;
        tcp_keep_alive = keepAliveIdle;
        tcp_keep_alive_interval = keepAliveInterval;
        multiplex = {
          enabled = true;
          protocol = "smux";
          padding = true;
          max_connections = muxLinks;
          min_streams = muxStreamsBeforeNewLink;
        };
        domain_resolver = "bootstrap";
        tls = {
          enabled = true;
          server_name = sni;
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

    experimental.cache_file = {
      enabled = true;
      store_fakeip = true;
    };

    route = {
      rules =
        [
          {
            network = "udp";
            port = httpsPort;
            action = "reject";
          }
          {
            port = dnsPort;
            action = "sniff";
            sniffer = ["dns"];
            timeout = dnsSniffTimeout;
          }
          {
            protocol = "dns";
            action = "hijack-dns";
          }
        ]
        ++ optionals (forwardHostnames != []) [
          {
            domain = forwardHostnames;
            port = httpsPort;
            action = "reject";
          }
        ]
        ++ optionals onlyIPv4 [
          {
            ip_cidr = [anyIPv6];
            action = "reject";
          }
        ];
      final = "proxy";
      auto_detect_interface = true;
      default_domain_resolver = "remote";
    };
  };
in {
  inherit loopback httpPort secretDir servicePort deviceAddress deviceHost mkSettings mkClientProfile;
  user = config.users.users.sing-box.name;
  group = config.users.groups.sing-box.name;
}
