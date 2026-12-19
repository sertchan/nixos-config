# nix/modules/services

```text
./networking     # DNS stack, Reality proxy, traffic shaping, zapret and wireshark
./signed-upgrade # GPG-verified auto-upgrade unit with DNS health check and rollback
./stella         # host tuning and hardware telemetry exporters for Stella scans
```

Every service here is opt-in and gated behind `modules.services.<name>.enable`. Importing a service does nothing until a host turns it on
