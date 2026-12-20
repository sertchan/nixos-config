let
  edition = "2024";
  rustRoot = ../../rust;
  jsonSrc = rustRoot + "/lib/json.rs";
  lintSrc = "repo/lint/main.rs";
  lintModules = map (name: "repo/lint/${name}.rs") [
    "commits"
    "git"
    "hooks"
    "lockfile"
    "rust"
    "sources"
  ];
  stellaModules = ["stella/atomic.rs"];
  moduleSources = lintModules ++ stellaModules;
  resolveSrc = lib: src:
    if builtins.isPath src
    then src
    else let
      inherit (lib.fileset) toSource unions;
      inherit (lib.lists) optionals;
      inherit (lib.strings) hasPrefix;
      files = [src] ++ optionals (src == lintSrc) lintModules ++ optionals (hasPrefix "stella/" src) stellaModules;
      filtered = toSource {
        root = rustRoot;
        fileset = unions (map (file: rustRoot + "/${file}") files);
      };
    in "${filtered}/${src}";

  cfgFlags = [
    "--check-cfg"
    "cfg(harness)"
    "--check-cfg"
    "cfg(test)"
  ];

  clippyFlags = [
    "-D"
    "warnings"
    "-W"
    "clippy::all"
    "-W"
    "clippy::allow_attributes"
    "-W"
    "clippy::cast_lossless"
    "-W"
    "clippy::cloned_instead_of_copied"
    "-W"
    "clippy::dbg_macro"
    "-W"
    "clippy::explicit_iter_loop"
    "-W"
    "clippy::flat_map_option"
    "-W"
    "clippy::if_not_else"
    "-W"
    "clippy::implicit_clone"
    "-W"
    "clippy::items_after_statements"
    "-W"
    "clippy::large_types_passed_by_value"
    "-W"
    "clippy::manual_let_else"
    "-W"
    "clippy::manual_string_new"
    "-W"
    "clippy::match_same_arms"
    "-W"
    "clippy::mem_forget"
    "-W"
    "clippy::needless_pass_by_value"
    "-W"
    "clippy::needless_raw_string_hashes"
    "-W"
    "clippy::option_option"
    "-W"
    "clippy::panic"
    "-W"
    "clippy::redundant_clone"
    "-W"
    "clippy::redundant_closure_for_method_calls"
    "-W"
    "clippy::ref_option"
    "-W"
    "clippy::semicolon_if_nothing_returned"
    "-W"
    "clippy::single_match_else"
    "-W"
    "clippy::todo"
    "-W"
    "clippy::unimplemented"
    "-W"
    "clippy::uninlined_format_args"
    "-W"
    "clippy::unnecessary_wraps"
    "-W"
    "clippy::unnested_or_patterns"
    "-W"
    "clippy::unreadable_literal"
    "-W"
    "clippy::unused_async"
    "-W"
    "clippy::unwrap_used"
    "-W"
    "clippy::wildcard_imports"
  ];

  mkJsonLib = pkgs: let
    src = resolveSrc pkgs.lib "lib/json.rs";
  in
    pkgs.runCommandLocal "nixos-json-rlib" {
      nativeBuildInputs = [pkgs.gcc pkgs.rustc];
    } ''
      mkdir -p "$out/lib"
      rustc --crate-type rlib --crate-name nixos_json -O -D warnings -C overflow-checks=on --edition ${edition} -o "$out/lib/libnixos_json.rlib" ${src}
    '';

  jsonFlags = pkgs: useJson:
    pkgs.lib.lists.optionals useJson [
      "--extern"
      "nixos_json=${mkJsonLib pkgs}/lib/libnixos_json.rlib"
    ];

  mkRustTool = {
    pkgs,
    name,
    src,
    env ? {},
    extraFlags ? [],
    useJson ? false,
  }: let
    inherit (pkgs.lib.strings) escapeShellArgs;

    flags =
      [
        "-O"
        "-D"
        "warnings"
        "-C"
        "strip=symbols"
        "-C"
        "overflow-checks=on"
        "-C"
        "lto=thin"
        "--edition"
        edition
      ]
      ++ cfgFlags
      ++ jsonFlags pkgs useJson
      ++ extraFlags;
  in
    pkgs.runCommandLocal name (
      {
        nativeBuildInputs = [pkgs.gcc pkgs.rustc];
        meta.mainProgram = name;
      }
      // env
    ) ''
      mkdir -p "$out/bin"
      rustc ${escapeShellArgs flags} -o "$out/bin/${name}" ${resolveSrc pkgs.lib src}
    '';

  mkRustTest = {
    pkgs,
    name,
    src,
    useJson ? false,
  }: let
    inherit (pkgs.lib.strings) escapeShellArgs;

    flags =
      [
        "--test"
        "-D"
        "warnings"
        "--edition"
        edition
      ]
      ++ cfgFlags
      ++ jsonFlags pkgs useJson;
  in
    pkgs.runCommand "check-${name}" {
      nativeBuildInputs = [pkgs.gcc pkgs.rustc];
    } ''
      rustc ${escapeShellArgs flags} -o ${name}-test ${resolveSrc pkgs.lib src}
      ./${name}-test
      touch "$out"
    '';

  mkArmTests = {
    pkgs,
    jsonBins,
    plainBins,
  }: let
    inherit (pkgs.lib.meta) getExe';
    inherit (pkgs.lib.strings) concatMapStringsSep escapeShellArgs;
    cross = pkgs.pkgsCross.aarch64-multiplatform;
    inherit (cross.stdenv) cc;
    target = cross.stdenv.hostPlatform.config;
    flags = escapeShellArgs (["--target" target "--edition" edition "-D" "warnings" "-C" "linker=${getExe' cc "${cc.targetPrefix}cc"}"] ++ cfgFlags);
    run = extern: src: ''
      echo "${src}"
      rustc ${flags} --test ${extern} -o tests ${resolveSrc pkgs.lib src}
      ${getExe' pkgs.qemu_test "qemu-aarch64"} ./tests --test-threads=1
    '';
    json = "lib/json.rs";
  in
    pkgs.runCommand "check-aarch64-rust" {
      nativeBuildInputs = [cross.buildPackages.rustc cc];
    } ''
      rustc ${flags} --crate-type rlib --crate-name nixos_json -o libnixos_json.rlib ${resolveSrc pkgs.lib json}
      ${concatMapStringsSep "\n" (run "--extern nixos_json=libnixos_json.rlib") jsonBins}
      ${concatMapStringsSep "\n" (run "") ([json] ++ plainBins)}
      touch "$out"
    '';

  mkRustClippy = {
    pkgs,
    name,
    src,
    crateType ? "bin",
    extraFlags ? [],
    useJson ? false,
  }: let
    inherit (pkgs.lib.strings) escapeShellArgs;

    flags =
      [
        "--crate-type"
        crateType
        "--emit=metadata"
        "--edition"
        edition
      ]
      ++ cfgFlags
      ++ clippyFlags
      ++ jsonFlags pkgs useJson
      ++ extraFlags;
  in
    pkgs.runCommand "check-clippy-${name}" {
      nativeBuildInputs = [pkgs.clippy pkgs.gcc pkgs.rustc];
    } ''
      clippy-driver ${escapeShellArgs flags} -o main.rmeta ${resolveSrc pkgs.lib src}
      touch "$out"
    '';
in {
  inherit edition rustRoot jsonSrc lintSrc moduleSources cfgFlags clippyFlags mkJsonLib mkRustTool mkRustTest mkRustClippy mkArmTests;
}
