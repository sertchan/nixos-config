# nix/modules/profiles

```nix
./headless.nix         # server defaults (watchdog, no emergency mode, no fonts or sleep)
./isp/turk-telekom.nix # workarounds for turk telekom (ipv4-only, zapret, upload shaper)
```

profiles only flip options on other modules for a specific setup, so machines elsewhere can leave them off
