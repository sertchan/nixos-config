{
  pkgs,
  rust,
}: let
  inherit (pkgs.lib.meta) getExe getExe';

  evalStats = rust.mkRustTool {
    inherit pkgs;
    name = "nixos-eval-stats";
    src = "repo/eval-stats.rs";
    useJson = true;
    env.NIX_BIN = getExe' pkgs.nix "nix";
  };

  lint = rust.mkRustTool {
    inherit pkgs;
    name = "nixos-lint";
    src = rust.lintSrc;
    useJson = true;
    env = {
      GIT_BIN = getExe pkgs.gitMinimal;
      EVAL_STATS_BIN = getExe evalStats;
    };
  };

  preCommit = rust.mkRustTool {
    inherit pkgs;
    name = "nixos-config-pre-commit";
    src = "repo/pre-commit.rs";
    env = {
      GIT_BIN = getExe pkgs.gitMinimal;
      ALEJANDRA_BIN = getExe pkgs.alejandra;
      STATIX_BIN = getExe pkgs.statix;
      STATIX_CONFIG = "${./statix.toml}";
      DEADNIX_BIN = getExe pkgs.deadnix;
      RUSTFMT_BIN = getExe pkgs.rustfmt;
      STYLUA_BIN = getExe pkgs.stylua;
      LINT_BIN = getExe lint;
      GITLEAKS_BIN = getExe pkgs.gitleaks;
      TYPOS_BIN = getExe pkgs.typos;
      TYPOS_CONFIG = "${./typos.toml}";
    };
  };

  commitMsg = rust.mkRustTool {
    inherit pkgs;
    name = "nixos-config-commit-msg";
    src = "repo/commit-msg.rs";
    env.LINT_BIN = getExe lint;
  };

  prePush = rust.mkRustTool {
    inherit pkgs;
    name = "nixos-config-pre-push";
    src = "repo/pre-push.rs";
    env.LINT_BIN = getExe lint;
  };
in {
  inherit evalStats lint preCommit commitMsg prePush;
}
