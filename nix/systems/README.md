# nix/systems

```nix
./default.nix  # Machine registry (only file reaching into nix/modules)
./mk-host.nix  # Shared host builder
./fleet.toml   # Static machine inventory shared across hosts
./arda-nirvana # Laptop hardware facts, power limits and enabled services
```

## How machines are built?

`default.nix` is the only file in the tree allowed to import paths under `nix/modules/`. It groups modules into named layers (core, services, profiles, desktop, hardware) and hands each machine only the layers it needs.

`mk-host.nix` wraps nixosSystem with readOnlyPkgs so every host reuses the shared package set from `nix/default.nix` instead of evaluating nixpkgs twice. It also sets the hostname from the host key and automatically imports `./<name>` when that folder exists.

`fleet.toml` holds non-secret machine facts (architecture, role, location, and optional static addresses or Wake-on-LAN NIC) read by `nix/modules/options/fleet.nix`. Keeping fleet metadata in a static TOML file lets hosts read about each other without triggering cross-host NixOS evaluation.

`default.nix` also registers `installer`, a minimal Perl-free install ISO built from `nix/modules/iso/`. Build it on demand with `nix build .#nixosConfigurations.installer.config.system.build.isoImage`.

## Adding a second machine

1. Add an entry for the machine in `fleet.toml`.
2. Create a folder `./<hostname>/` with `default.nix` (services, users, timezone, state version) and `system.nix` (disks and hardware scan).
3. Add a `mkHost "<hostname>" { ... }` call in `default.nix` picking only the layers that box needs (for example core, headless, cloud, and openssh for a VPS).
