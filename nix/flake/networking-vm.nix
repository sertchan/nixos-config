{nixosModules}: {
  name = "networking";
  nodes.machine = {pkgs, ...}: {
    imports = [nixosModules.trafficShaping nixosModules.realityProxy];
    environment.systemPackages = [pkgs.iproute2];
    modules.services = {
      trafficShaping = {
        enable = true;
        interface = "eth1";
        uploadKbit = 19000;
        burstBytes = 2500000;
        downloadKbit = 92000;
      };
      realityProxy = {
        enable = true;
        endpoint = "edge.example.com";
        users.client = {};
      };
    };
  };
  testScript = ''
    machine.wait_for_unit("multi-user.target")
    machine.wait_for_unit("traffic-shaping.service")
    queues = "tc qdisc show dev eth1"
    machine.succeed(f"{queues} | grep 'qdisc tbf 1: root.*rate 19Mbit'")
    download = "tc qdisc show dev ifb-download | grep 'cake .*bandwidth 92Mbit.*overhead 46'"
    redirect = "tc filter show dev eth1 ingress | grep 'Redirect to device ifb-download'"
    machine.succeed(download, redirect)
    machine.succeed("systemctl stop traffic-shaping")
    machine.fail(f"{queues} | grep -E 'qdisc (tbf|ingress)'")
    machine.fail("ip link show ifb-download")
    machine.succeed("systemctl start traffic-shaping")
    machine.succeed(download, redirect)
    machine.succeed(f"{queues} | grep 'qdisc fq .*parent 1:1'")
    machine.wait_for_unit("sing-box.service")
    listener = "ss -Hltpn sport = :10443 | grep -F sing-box"
    machine.wait_until_succeeds(listener)
    key = "/var/lib/sing-box/reality/public_key"
    machine.succeed(f"test -s {key} && cp {key} /tmp/original.pub")
    machine.succeed("systemctl restart sing-box-reality-keys sing-box")
    machine.wait_until_succeeds(listener)
    machine.succeed(f"cmp /tmp/original.pub {key}")
  '';
}
