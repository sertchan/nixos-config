# nix/modules/profiles/isp

```nix
./turk-telekom.nix # Turk Telekom defaults (IPv4-first routing and zapret DPI bypass)
```

ISP-specific workarounds live here so a laptop moved abroad or a server on another provider does not inherit Turkish ISP quirks.

## Why `turk-telekom.nix` exists?

Turk Telekom assigns broken or poorly routed IPv6 alongside heavy TCP/SNI DPI. When `modules.profiles.isp.turkTelekom.enable` is on, it:

- Turns on `modules.services.zapret` by default (and asserts zapret stays on whenever realityProxy is enabled).
- Sets `networking.getaddrinfo.precedence` so curl, Nix, browsers, and apps prefer IPv4 over dead IPv6 paths (Firefox also reads this to turn off IPv6 lookups).
- Moves NetworkManager IPv6 routes into a separate routing table (`ipv6RouteTable = 100`) out of the main table.
- Forces `realityProxy.addressStrategy` to prefer_ipv4 so outbound proxy connections stay on working IPv4.
