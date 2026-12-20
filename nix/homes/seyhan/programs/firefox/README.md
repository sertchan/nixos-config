# nix/homes/seyhan/programs/firefox

```nix
./default.nix    # Imports the four Firefox policy modules
./browser.nix    # Default 110% zoom, hardware accel, HTTP/3 + 0-RTT and IPv6 toggle
./extensions.nix # Force-installed uBlock Origin (with filter lists) and SponsorBlock
./interface.nix  # Hides bookmarks bar, menu bar, top sites, PiP toggle and sets dark UI
./privacy.nix    # Disables telemetry, accounts, autofill, DoH and enforces HTTPS-only
```

Everything is enforced through Firefox enterprise policies (`programs.firefox.policies`) so fresh profiles come up locked down without manual clicks.

- `browser.nix` reads `osConfig.networking.getaddrinfo.precedence` and turns off IPv6 DNS lookups automatically when the host prefers IPv4 (for example under Turk Telekom), while leaving IPv6 on everywhere else.
- `extensions.nix` blocks all unmanaged addons and force-installs uBlock Origin (preconfigured with privacy, cookie, annoyance, and Turkish TUR-0 filter lists) and SponsorBlock in both normal and private windows.
- `privacy.nix` turns off Firefox's built-in DNS-over-HTTPS so queries always go through the host's local Pi-hole + Unbound resolver.
