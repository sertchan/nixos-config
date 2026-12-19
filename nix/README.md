# nix

```nix
./default.nix # flake entry, wires hosts, checks, shell and fmt
./flake       # checks, formatter, hooks, rust builder and dev shell
./hosts       # machines and their hardware facts
./modules     # nixos modules split by area
./homes       # home manager configs, one dir per user
```

everything nix sits here. root `flake.nix` only pins inputs and points into this dir
