# nix/homes

```nix
./default.nix # Wires Home Manager for every configured user with a folder here
./seyhan      # User environment for seyhan
```

Home Manager runs as a NixOS module (`useGlobalPkgs = true`, `useUserPackages = true`), so system and user packages share one `nixpkgs` evaluation.

## What `default.nix` gives every user?

- Automatically maps each username in `modules.system.users` to `./<user>` if that directory exists.
- Syncs `home.stateVersion` from `osConfig.system.stateVersion` so it is only declared once.
- Disables Home Manager HTML, JSON, and manpage manuals to shrink closure size.
- Forces `xdg.portal.enable = false` inside Home Manager so portals stay managed by NixOS.
- Sets `backupFileExtension = "backup"` and passes `rust` via `extraSpecialArgs`.
