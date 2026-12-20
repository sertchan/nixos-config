# rust/lib

```nix
./json.rs # zero-crate rfc 8259 json parser, encoder and equality helper (libnixos_json.rlib)
```

compiled once by `nix/flake/rust.nix` and linked into every rust tool that reads or writes json
