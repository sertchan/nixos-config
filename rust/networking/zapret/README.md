# rust/networking/zapret

```nix
./cleanup.rs            # prunes aged hostlist entries, trims debug.log and deletes idle networks
./network-dispatcher.rs # networkmanager hook that triggers folder switch and restarts nfqws2 if needed
./network-select.rs     # detects active nm connection uuid and atomically points current/ at its folder
```

used by `nix/modules/services/networking/zapret`
