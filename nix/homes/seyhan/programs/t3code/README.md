# nix/homes/seyhan/programs/t3code

```nix
./default.nix    # wraps t3code-unwrapped and injects the antigravity usage probe
./usage.mjs      # reads antigravity cli quota output for t3 code's usage widget
./usage.test.mjs # node --test suite run during build and nix flake check
```

patched at build time so t3 code can display oauth quota windows from `antigravity-cli`
