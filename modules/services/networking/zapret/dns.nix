{
  config,
  lib,
  ...
}: let
  inherit (builtins) listToAttrs;
  inherit (lib.modules) mkAfter mkIf;
  inherit (lib.strings) optionalString;

  cfg = config.modules.services.zapret;
  zapret2 = config.services.zapret2;
  shared = import ./shared.nix {inherit config lib;};
in
  mkIf cfg.enable {
    services.zapret2.profiles = listToAttrs (map (family: {
        name = "dns-tcp-${family}";
        value.parameters = shared.dnsOverTcpDesync family;
      })
      shared.ipFamilies);

    networking.nftables.tables.zapret2.content = mkAfter ''
      chain dns_post {
        type filter hook postrouting priority 101; policy accept;
        ${optionalString (zapret2.firewall.interfaces != null) "oifname != $WAN return"}
        ip daddr @local4 return
        ip6 daddr @local6 return
        meta mark & $DESYNC_MARK != 0 return
        meta l4proto tcp tcp dport ${toString shared.dnsPort} ${shared.packetFilter "original"} queue num ${toString zapret2.firewall.queue} bypass
      }
      chain dns_pre {
        type filter hook prerouting priority -101; policy accept;
        ${optionalString (zapret2.firewall.interfaces != null) "iifname != $WAN return"}
        ip saddr @local4 return
        ip6 saddr @local6 return
        ct mark & ${shared.stellaConnectionMark} != 0 return
        meta mark & $DESYNC_MARK == 0 meta l4proto tcp tcp sport ${toString shared.dnsPort} ${shared.packetFilter "reply"} queue num ${toString zapret2.firewall.queue} bypass
      }
    '';
  }
