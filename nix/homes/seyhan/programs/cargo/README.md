# nix/homes/seyhan/programs/cargo

```nix
./default.nix # Installs cargo-sweep and mold, configures mold linker flags
```

Configures Cargo (with `package = null` so toolchains come from dev shells) to link x86_64 Linux Rust binaries with mold, cutting incremental link times, and installs cargo-sweep to clean stale `target/` build artifacts.
