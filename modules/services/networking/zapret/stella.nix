{
  config,
  lib,
  utils,
  ...
}: let
  inherit (builtins) attrNames concatLists filter;
  inherit (lib.strings) hasPrefix intersperse;
  inherit (lib.meta) getExe;
  inherit (lib.modules) mkAfter mkIf;

  cfg = config.modules.services.zapret;
  zapret2 = config.services.zapret2;
  shared = import ./shared.nix {inherit config lib;};

  stellaGroup = "stella-dpi";
  stellaGid = 2470;
  stellaQueue = zapret2.firewall.queue + 2;
  stellaConnectionMark = "0x08000000";
  dnsPort = 53;
  dnsLengthPrefixEnd = 2;

  hostlistFreeProfiles =
    map (name: ["--name=stella-${name}"] ++ filter (arg: !hasPrefix "--hostlist" arg) zapret2.profiles.${name}.parameters)
    (attrNames zapret2.profiles);

  dnsOverUdpProfile = [
    "--name=stella-dns-udp"
    "--filter-udp=${toString dnsPort}"
    "--payload=dns_query"
    "--lua-desync=send:ipfrag"
    "--lua-desync=drop"
  ];

  dnsOverTcpProfile = [
    "--name=stella-dns-tcp"
    "--filter-tcp=${toString dnsPort}"
    "--payload=known,unknown"
    "--lua-desync=multisplit:pos=${toString dnsLengthPrefixEnd}"
  ];

  profileArgs = concatLists (intersperse ["--new"] (hostlistFreeProfiles ++ [dnsOverUdpProfile dnsOverTcpProfile]));
in
  mkIf cfg.enable {
    users = {
      groups.${stellaGroup}.gid = stellaGid;
      users.seyhan.extraGroups = [stellaGroup];
    };

    environment.sessionVariables.STELLA_GROUP = stellaGroup;

    networking.nftables.tables.zapret2.content = mkAfter ''
      chain stella_mark {
        type filter hook output priority -150; policy accept;
        meta skgid ${toString stellaGid} ct mark set ct mark | ${stellaConnectionMark}
      }
      chain stella_post {
        type filter hook postrouting priority 99; policy accept;
        oifname != $WAN return
        ip daddr @local4 return
        ip6 daddr @local6 return
        ct mark & ${stellaConnectionMark} == 0 return
        meta mark & $DESYNC_MARK != 0 return
        meta l4proto tcp tcp dport { ${toString dnsPort}, 80, 443 } ct original packets $PKT queue num ${toString stellaQueue} bypass
        meta l4proto udp udp dport ${toString dnsPort} ct original packets $PKT queue num ${toString stellaQueue} bypass
      }
      chain stella_skip_hostlist {
        type filter hook postrouting priority 100; policy accept;
        ct mark & ${stellaConnectionMark} == 0 return
        meta l4proto tcp tcp dport $TCP_PORT ct original packets $PKT meta mark & $DESYNC_MARK == 0 meta mark set meta mark | $DESYNC_MARK
      }
      chain stella_pre {
        type filter hook prerouting priority -102; policy accept;
        iifname != $WAN return
        ip saddr @local4 return
        ip6 saddr @local6 return
        ct mark & ${stellaConnectionMark} == 0 return
        meta mark & $DESYNC_MARK == 0 meta l4proto tcp tcp sport { ${toString dnsPort}, 80, 443 } ct reply packets $PKT queue num ${toString stellaQueue} bypass
      }
    '';

    systemd.services."nfqws2@stella" = {
      overrideStrategy = "asDropin";
      wantedBy = ["multi-user.target"];
      serviceConfig =
        shared.nfqwsHardening
        // {
          ExecStart = [
            ""
            (utils.escapeSystemdExecArgs (
              [
                (getExe zapret2.package)
                "--qnum=${toString stellaQueue}"
                "--fwmark=${zapret2.firewall.desyncFwmark}"
              ]
              ++ shared.luaInit
              ++ profileArgs
            ))
          ];
          DynamicUser = true;
        };
    };
  }
