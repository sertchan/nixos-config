# rust/networking/zapret

```nix
./cleanup.rs            # Prunes aged hostlist domains, trims debug.log and removes idle networks
./network-dispatcher.rs # NetworkManager hook triggering folder switch and nfqws2 restart
./network-select.rs     # Finds active NM connection UUID and updates the current/ symlink
```

Called by `nix/modules/services/networking/zapret`:

- `network-select.rs` reads the active NetworkManager connection UUID and atomically points `/var/lib/zapret/current` at that network's folder so each Wi-Fi keeps its own learned DPI domains.
- `network-dispatcher.rs` runs from NetworkManager's dispatcher hooks when connectivity changes and restarts `nfqws2` only if the active folder changed.
- `cleanup.rs` runs on a timer to keep hostlists and logs bounded and clear networks not seen in a long time.
