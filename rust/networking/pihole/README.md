# rust/networking/pihole

```nix
./cache.rs   # dumps and restores unbound's dns cache across restarts
./gravity.rs # runs pihole -g and signals pihole-ftl to reload
./lists.rs   # syncs declared blocklists with pi-hole's local rest api over raw tcp
```

wired by the systemd units under `nix/modules/services/networking/pihole`
