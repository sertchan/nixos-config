# nix/homes/seyhan/programs/t3code

```nix
./default.nix    # Patches t3code-unwrapped and wraps t3 + t3code-desktop with makeBinaryWrapper
./usage.mjs      # Reads antigravity-cli quota summary for T3 Code's usage widget
./usage.test.mjs # node --test unit suite run during build and nix flake check
```

Patches T3 Code at build time so its Antigravity usage probe can read OAuth quota windows from `antigravity-cli`, validates the patched server bundle with `node --check`, and runs `usage.test.mjs` both inside the package build and as a flake check.
