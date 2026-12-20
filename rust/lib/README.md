# rust/lib

```nix
./json.rs # RFC 8259 JSON parser, encoder and helper methods
```

Compiled once as `libnixos_json.rlib` by `nix/flake/rust.nix` and linked into every Rust tool that reads or writes JSON. Nesting depth is capped at 64 so malformed input cannot blow the stack.
