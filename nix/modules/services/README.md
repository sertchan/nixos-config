# nix/modules/services

```nix
./networking     # dns, reality proxy, traffic shaping, zapret, wireshark
./signed-upgrade # auto-upgrade that checks my gpg signature and rolls back on failure
./stella         # host tweaks and hardware counters for stella scans
```

nothing here runs by default, each one needs `.enable = true` in a host file
