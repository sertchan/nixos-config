# nix/homes/seyhan/programs/git

```nix
./default.nix # gitMinimal, GPG signing, modern diff/merge/rebase defaults and delta
```

Uses `pkgs.gitMinimal` (a smaller closure without Perl/Tk extras) and signs every commit with OpenPGP using `signedUpgrade.fingerprint` when enabled.

## Key Git defaults enabled

- Histogram diff algorithm with moved-line coloring and mnemonic prefixes.
- `zdiff3` merge conflict style (shows base, ours, and theirs).
- Rebase auto-squash, auto-stash, and stacked-branch `updateRefs`.
- Automatic conflict memory via rerere.
- Prune on fetch, fast-forward only pulls, automatic upstream push, verbose commits, and branches sorted by latest commit date.
- Object integrity checks (`fsckObjects`) on transfer, fetch, and receive.
- Global ignores for Nix result symlinks, `.direnv/`, `target/`, swap files, and `.DS_Store`.
- Rust delta wired as the Git diff pager with line numbers and section navigation.
