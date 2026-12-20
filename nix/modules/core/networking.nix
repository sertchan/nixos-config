{lib, ...}: let
  inherit (lib.modules) mkDefault;

  mib = 1024 * 1024;
  maxSocketBufferBytes = 16 * mib;
  unsentQueueBytes = 64 * 1024;

  networkHardening = {
    "net.ipv4.conf.all.accept_redirects" = 0;
    "net.ipv4.conf.default.accept_redirects" = 0;
    "net.ipv6.conf.all.accept_redirects" = 0;
    "net.ipv6.conf.default.accept_redirects" = 0;
    "net.ipv4.conf.all.secure_redirects" = 0;
    "net.ipv4.conf.default.secure_redirects" = 0;
    "net.ipv4.conf.all.send_redirects" = 0;
    "net.ipv4.conf.default.send_redirects" = 0;
    "net.ipv4.conf.all.accept_source_route" = 0;
    "net.ipv4.conf.default.accept_source_route" = 0;
    "net.ipv6.conf.all.accept_source_route" = 0;
    "net.ipv6.conf.default.accept_source_route" = 0;
    "net.ipv4.conf.all.rp_filter" = 2;
    "net.ipv4.conf.default.rp_filter" = 2;
    "net.ipv4.tcp_syncookies" = 1;
    "net.ipv4.tcp_rfc1337" = 1;
    "net.ipv4.icmp_echo_ignore_broadcasts" = 1;
    "net.ipv4.icmp_ignore_bogus_error_responses" = 1;
  };

  tcpTuning = {
    "net.core.default_qdisc" = "fq";
    "net.ipv4.tcp_congestion_control" = "bbr";
    "net.ipv4.tcp_ecn" = 1;
    "net.ipv4.tcp_slow_start_after_idle" = 0;
    "net.ipv4.tcp_notsent_lowat" = unsentQueueBytes;
    "net.ipv4.tcp_fastopen" = 3;
    "net.ipv4.tcp_thin_linear_timeouts" = 1;
    "net.ipv4.tcp_mtu_probing" = 1;
    "net.ipv4.tcp_fin_timeout" = 15;
    "net.core.somaxconn" = 8192;
    "net.ipv4.tcp_max_syn_backlog" = 8192;
    "net.core.rmem_max" = maxSocketBufferBytes;
    "net.core.wmem_max" = maxSocketBufferBytes;
    "net.ipv4.tcp_wmem" = "4096 65536 ${toString maxSocketBufferBytes}";
  };
in {
  networking = {
    nftables.enable = mkDefault true;
    firewall = {
      allowPing = mkDefault false;
      logReversePathDrops = mkDefault true;
      logRefusedConnections = mkDefault false;
    };
    networkmanager = {
      enable = mkDefault true;
      unmanaged = [
        "interface-name:br-*"
        "interface-name:docker*"
        "interface-name:tailscale*"
        "interface-name:virbr*"
        "interface-name:waydroid*"
      ];
      wifi = {
        macAddress = "stable-ssid";
        scanRandMacAddress = true;
      };
    };
  };

  boot = {
    kernelModules = [
      "sch_fq"
      "tls"
    ];
    kernel.sysctl = networkHardening // tcpTuning;
  };

  systemd = {
    network.wait-online.enable = mkDefault false;
    services = {
      NetworkManager-wait-online.enable = mkDefault false;
      systemd-resolved.stopIfChanged = false;
    };
  };

  services = {
    ntpd-rs = {
      enable = mkDefault true;
      useNetworkingTimeServers = false;
      settings.source = [
        {
          mode = "nts";
          address = "time.cloudflare.com";
        }
        {
          mode = "nts";
          address = "nts.netnod.se";
        }
        {
          mode = "nts";
          address = "ptbtime1.ptb.de";
        }
        {
          mode = "nts";
          address = "ptbtime2.ptb.de";
        }
      ];
    };

    resolved = {
      enable = mkDefault true;
      settings = {
        Resolve = {
          DNSOverTLS = mkDefault "true";
          Domains = ["~."];
          LLMNR = "false";
          MulticastDNS = "false";
          FallbackDNS = [];
        };
      };
    };
  };
}
