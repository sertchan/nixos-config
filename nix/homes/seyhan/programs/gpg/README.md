# nix/homes/seyhan/programs/gpg

```nix
./default.nix # Enables GPG and gpg-agent with pinentry-qt
```

Enables GPG and `gpg-agent` with pinentry-qt and an 8 week cache TTL so signing commits during long sessions does not repeatedly prompt for the passphrase.
