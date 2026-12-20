# nix

```nix
./default.nix # flake entry, wires systems, modules, packages, apps, checks, shell and fmt
./flake       # checks, packages, apps, modules, formatter, hooks, rust builder and dev shell
./systems     # machines and their hardware facts
./modules     # nixos modules split by area
./homes       # home manager configs, one dir per user
```

everything nix sits here. root `flake.nix` only pins inputs and points into this dir
