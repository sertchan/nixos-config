{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib.meta) getExe;
  inherit (lib.modules) mkIf;

  cfg = config.modules.services.wireguardServer;
  inherit (config.networking.nftables) tables;
  nat = tables.nixos-nat;
  zapret = tables.zapret2;

  renderTable = table: ''
    table ${table.family} ${table.name} {
      ${table.content}
    }
  '';

  routedTables = pkgs.writeText "wireguard-zapret-order.nft" (renderTable zapret + renderTable nat);

  chainPriority = table: ''
    nft -j list chain ${table.family} ${table.name} post | jq -e '[.nftables[] | .chain? | select(. != null) | .prio] | first'
  '';

  compareOrder = pkgs.writeShellApplication {
    name = "wireguard-zapret-order";
    runtimeInputs = with pkgs; [gnugrep jq nftables];
    text = ''
      nft --file ${routedTables}
      nat=$(${chainPriority nat})
      zapret=$(${chainPriority zapret})
      if [ "$zapret" -le "$nat" ]; then
        echo "zapret2 postrouting runs at $zapret, before masquerade at $nat, so tunnel clients would reach nfqws2 with their private source" >&2
        exit 1
      fi
      if ! nft list chain ${nat.family} ${nat.name} post | grep -q 'iifname "${cfg.interface}".* masquerade'; then
        echo "${nat.name} has no masquerade for ${cfg.interface}" >&2
        exit 1
      fi
    '';
  };

  orderCheck = pkgs.runCommand "wireguard-zapret-order-test" {nativeBuildInputs = [pkgs.util-linux];} ''
    unshare --user --map-current-user --net --keep-caps ${getExe compareOrder}
    touch "$out"
  '';
in
  mkIf cfg.enable {
    system = {
      build.wireguardZapretOrderTest = orderCheck;
      checks = [orderCheck];
    };
  }
