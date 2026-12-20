# rust/signed-upgrade

```nix
./upgrade.rs # fetches origin, verifies gpg signature and ancestry, switches with timeout and rolls back on failure
./harness.rs # 12-scenario test runner with fake nixos-rebuild, nix-env and dig shims
```

wired by `nix/modules/services/signed-upgrade`
