# nix/homes/seyhan/programs/firefox

```nix
./default.nix    # Imports the four Firefox policy modules
./browser.nix    # Default 110% zoom, hardware accel, HTTP/3 and 0-RTT
./extensions.nix # Force-installed uBlock Origin (with filter lists) and SponsorBlock
./interface.nix  # Hides bookmarks bar, menu bar, top sites, PiP toggle and sets dark UI
./privacy.nix    # Disables telemetry, accounts, autofill, DoH and enforces HTTPS-only
```

Everything is enforced through Firefox enterprise policies (`programs.firefox.policies`) so fresh profiles come up locked down without manual clicks.

- `browser.nix` turns on hardware acceleration, HTTP/3 and 0-RTT, and sets the default page zoom to 110 percent.
- `extensions.nix` blocks all unmanaged addons and force-installs uBlock Origin (preconfigured with privacy, cookie, annoyance, and Turkish TUR-0 filter lists) and SponsorBlock in both normal and private windows.
- `privacy.nix` turns off Firefox's built-in DNS-over-HTTPS so queries always go through the host's local Pi-hole + Unbound resolver.
