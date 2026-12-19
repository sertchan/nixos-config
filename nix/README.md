# nix

```text
./default.nix # flake entrypoint wiring hosts, checks, devShell and formatter
./flake       # checks, formatter, Rust builder, git hooks and lint configs
./hosts       # machine registry and per-host hardware/service choices
./modules     # reusable NixOS modules (core, desktop, hardware, profiles, services)
./homes       # Home Manager configurations mapped by mainUser
```

Every Nix file in this repository lives under this directory. `flake.nix` at the root only pins inputs and calls `./nix`
