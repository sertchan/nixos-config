# rust/networking/pihole

```nix
./cache.rs   # Saves and restores Unbound's DNS cache across restarts
./gravity.rs # Runs pihole -g and signals pihole-ftl to reload
./lists.rs   # Syncs declared adlists with Pi-hole's local REST API over raw TCP
```

Called by the units under `nix/modules/services/networking/pihole`:

- `cache.rs` dumps Unbound's DNS cache on stop and reloads it on start via `unbound-control` so restarts do not drop warm entries.
- `gravity.rs` refreshes Pi-hole's gravity database on a daily timer and signals pihole-ftl to reload.
- `lists.rs` talks straight to Pi-hole's loopback REST API over raw TCP using `nixos_json` (no curl, no jq), adding missing lists and removing unlisted ones.
