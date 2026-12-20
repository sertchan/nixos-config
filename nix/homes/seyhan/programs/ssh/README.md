# nix/homes/seyhan/programs/ssh

```nix
./default.nix # Hardened OpenSSH client defaults using programs.ssh.settings
```

Turns off Home Manager's legacy implicit defaults (`enableDefaultConfig = false`) and declares explicit `"*"` defaults:

- `ForwardAgent = false` and `AddKeysToAgent = "no"` so remote hosts cannot hijack local SSH keys.
- `HashKnownHosts = true` so `~/.ssh/known_hosts` does not leak plaintext hostnames.
- `ServerAliveInterval = 60` and `ServerAliveCountMax = 3` to detect dead links cleanly.
- `Compression = false` and `ControlMaster = "no"` by default.
