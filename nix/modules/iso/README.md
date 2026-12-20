# nix/modules/iso

```nix
./default.nix # Bases on minimal-new-kernel-no-zfs and imports parts below
./boot.nix    # Boots with toram and noquiet, disables mdadm swraid
./image.nix   # Deterministic ISO name, zstd squashfs and embedded /flake
./nix.nix     # Flakes enabled, no channels, fast parallel fetches
./system.nix  # Perl-free userborn + read-only etc overlay, minimal tools
```

Builds a small, self-contained bootable NixOS installer image wired as `nixosConfigurations.installer` in `nix/systems/default.nix`.

## How to build and why it exists?

Build it on demand with:

```sh
nix build .#nixosConfigurations.installer.config.system.build.isoImage
```

- `boot.nix` loads the squashfs into RAM (`toram`) so the USB stick can be unplugged after boot and installs run at memory speed.
- `image.nix` copies a clean snapshot of this flake into `/iso/flake` inside the live image so a fresh install does not need to clone Git first.
- `system.nix` removes documentation, nano, less, default packages, and Perl by pairing userborn with a read-only `/etc` overlay, raises open-file limits to 65536 for large install builds, and keeps only nixos-install, nixos-enter, nixos-rebuild, and gitMinimal.
