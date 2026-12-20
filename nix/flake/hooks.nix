{
  pkgs,
  rust,
}: let
  inherit (pkgs.lib.meta) getExe;

  lint = rust.mkRustTool {
    inherit pkgs;
    name = "nixos-lint";
    src = "repo/lint.rs";
    useJson = true;
    env.GIT_BIN = getExe pkgs.gitMinimal;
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
  inherit lint preCommit commitMsg prePush;
}
