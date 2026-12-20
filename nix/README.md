# nix

```nix
./default.nix # Flake entry point
./systems     # Machine registry and host facts
./homes       # Home Manager trees per user
./modules     # Reusable NixOS modules split by area
./flake       # Checks, apps, packages, formatter, hooks and shell
```

## How evaluation flows?

Root `flake.nix` pins three inputs (nixpkgs, home-manager, and sops-nix) and hands them to `default.nix`.

`default.nix` builds two shared package sets once for both x86_64-linux and aarch64-linux. One allows unfree packages and the other keeps unfree off (for checks, tools, and headless hosts). Both turn off deprecated package aliases, broken packages, unsupported systems, and insecure package exceptions.

Every output family comes out of its own subfolder:

- NixOS hosts from `systems/`
- Exported NixOS modules from `flake/modules.nix`
- Packages, apps, checks, dev shells, and the formatter from `flake/`
