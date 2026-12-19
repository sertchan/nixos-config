{
  config,
  lib,
  utils,
  ...
}: let
  inherit (builtins) attrValues concatLists filter sort;
  inherit (lib.meta) getExe;
  inherit (lib.modules) mkAfter mkIf;
  inherit (lib.strings) hasPrefix intersperse optionalString;

  cfg = config.modules.services.zapret;
  stella = config.modules.services.stella or {enable = false;};
  zapret2 = config.services.zapret2;
  shared = import ./shared.nix {inherit config lib;};

  inherit (shared) packetFilter;

  stellaGroup = "stella-dpi";
  stellaGid = 2470;
  stellaQueue = zapret2.firewall.queue + 2;
  inherit (shared) stellaConnectionMark;

  sortedProfiles = sort (a: b: a.priority < b.priority) (attrValues zapret2.profiles);

  hostlistFreeProfiles =
    map (profile: ["--name=stella-${profile.name}"] ++ filter (arg: !hasPrefix "--hostlist" arg) profile.parameters)
    sortedProfiles;

  profileArgs = concatLists (intersperse ["--new"] hostlistFreeProfiles);
in
  mkIf (cfg.enable && stella.enable) {
    assertions = [
      {
        assertion = zapret2.firewall.configureAutomatically && stellaQueue <= 65535;
        message = "zapret Stella queue needs services.zapret2.firewall.configureAutomatically set and services.zapret2.firewall.queue below 65534";
      }
    ];

    users = {
      groups.${stellaGroup}.gid = stellaGid;
      users.${stella.user}.extraGroups = [stellaGroup];
    };

    environment.sessionVariables.STELLA_GROUP = stellaGroup;

    networking.nftables.tables.zapret2.content = mkAfter ''
      chain stella_mark {
        type filter hook output priority -150; policy accept;
        meta skgid ${toString stellaGid} meta l4proto tcp tcp dport $TCP_PORT ct mark & ${stellaConnectionMark} == 0 ct mark set ct mark | ${stellaConnectionMark}
      }
      chain stella_post {
        type filter hook postrouting priority 99; policy accept;
        ${optionalString (zapret2.firewall.interfaces != null) "oifname != $WAN return"}
        ip daddr @local4 return
        ip6 daddr @local6 return
        ct mark & ${stellaConnectionMark} == 0 return
        meta mark & $DESYNC_MARK != 0 return
        meta l4proto tcp tcp dport $TCP_PORT ${packetFilter "original"} queue num ${toString stellaQueue} bypass
      }
      chain stella_skip_hostlist {
        type filter hook postrouting priority 100; policy accept;
        ${optionalString (zapret2.firewall.interfaces != null) "oifname != $WAN return"}
        ct mark & ${stellaConnectionMark} == 0 return
        meta l4proto tcp tcp dport $TCP_PORT ${packetFilter "original"} meta mark & $DESYNC_MARK == 0 meta mark set meta mark | $DESYNC_MARK
      }
      chain stella_pre {
        type filter hook prerouting priority -103; policy accept;
        ${optionalString (zapret2.firewall.interfaces != null) "iifname != $WAN return"}
        ip saddr @local4 return
        ip6 saddr @local6 return
        ct mark & ${stellaConnectionMark} == 0 return
        meta mark & $DESYNC_MARK == 0 meta l4proto tcp tcp sport $TCP_PORT ${packetFilter "reply"} queue num ${toString stellaQueue} bypass
      }
      chain stella_skip_pre {
        type filter hook prerouting priority -102; policy accept;
        ${optionalString (zapret2.firewall.interfaces != null) "iifname != $WAN return"}
        ct mark & ${stellaConnectionMark} == 0 return
        meta l4proto tcp tcp sport $TCP_PORT ${packetFilter "reply"} meta mark & $DESYNC_MARK == 0 meta mark set meta mark | $DESYNC_MARK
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
