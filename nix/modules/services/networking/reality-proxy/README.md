# nix/modules/services/networking/reality-proxy

```nix
./default.nix    # wires the reality proxy pieces together
./service.nix    # options, assertions, sing-box service hardening and nftables redirect
./shared.nix     # sing-box server and client config generators plus shared constants
./keys.nix       # oneshot unit that creates reality keypair, short id and client uuids
./nginx.nix      # optional local fallback website with let's encrypt cert
./share-link.nix # installs the sudo reality-link qr sharing tool
./checks.nix     # build-time sing-box config and forward policy check
./site           # static fallback html page served by nginx
```

rust helpers live under `rust/networking/reality-proxy`
