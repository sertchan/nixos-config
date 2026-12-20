{nixosModules}: {
  name = "dns";
  nodes.machine = {pkgs, ...}: {
    imports = [nixosModules.pihole];
    environment.systemPackages = [pkgs.dig];
    networking.hosts."192.0.2.1" = ["raw.githubusercontent.com"];
    modules.services.pihole = {
      enable = true;
      lists = ["file://${pkgs.writeText "blocked-domains" "blocked.example.org\n"}"];
    };
    services = {
      pihole-ftl.macvendorURL = "file://${pkgs.writeText "macvendor.db" ""}";
      resolved = {
        enable = true;
        settings.Resolve = {
          Domains = ["~."];
          FallbackDNS = [];
        };
      };
      unbound.settings.server = {
        local-zone = [''"example.org." static''];
        local-data = [
          ''"allowed.example.org. 60 IN A 192.0.2.10"''
          ''"blocked.example.org. 60 IN A 192.0.2.11"''
          ''"restarted.example.org. 60 IN A 192.0.2.12"''
        ];
      };
    };
  };
  testScript = {nodes, ...}: let
    cfg = nodes.machine.modules.services.pihole;
  in ''
    from datetime import timedelta
    dns_timeout = timedelta(seconds=30)
    machine.wait_for_unit("unbound.service")
    machine.wait_for_unit("systemd-resolved.service")
    machine.wait_for_unit("pihole-ftl.service")
    machine.wait_for_unit("pihole-lists.service", timeout=timedelta(seconds=90))
    upstream = "dig +tries=1 +time=2 @127.0.0.1 -p ${toString cfg.upstreamPort}"
    filter_dns = "dig +tries=1 +time=2 @127.0.0.1 -p ${toString cfg.port}"
    stub = "dig +tries=1 +time=2 @127.0.0.53"
    machine.succeed(f"{upstream} +short blocked.example.org | grep -Fx 192.0.2.11")
    for resolver in (filter_dns, stub):
        machine.wait_until_succeeds(f"{resolver} +short allowed.example.org | grep -Fx 192.0.2.10", timeout=dns_timeout)
        machine.wait_until_succeeds(f"{resolver} blocked.example.org | grep -F 'status: NXDOMAIN'", timeout=dns_timeout)
    machine.succeed("systemctl restart unbound pihole-ftl")
    machine.succeed("resolvectl flush-caches")
    machine.wait_until_succeeds(f"{stub} +short restarted.example.org | grep -Fx 192.0.2.12", timeout=dns_timeout)
    machine.succeed(f"{stub} blocked.example.org | grep -F 'status: NXDOMAIN'")
  '';
}
