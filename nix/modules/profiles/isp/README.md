# nix/modules/profiles/isp

```nix
./turk-telekom.nix # Turk Telekom defaults (zapret DPI bypass)
```

ISP-specific workarounds live here so a laptop moved abroad or a server on another provider does not inherit Turkish ISP quirks.

## Why `turk-telekom.nix` exists?

Turk Telekom runs heavy TCP and SNI inspection. When `modules.profiles.isp.turkTelekom.enable` is on, it turns on `modules.services.zapret` by default and requires zapret to stay on whenever realityProxy is enabled.
