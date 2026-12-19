{pkgs}:
pkgs.writeShellApplication {
  name = "nixos-config-pre-commit";
  runtimeInputs = [
    pkgs.git
    pkgs.alejandra
    pkgs.statix
    pkgs.deadnix
    pkgs.rustfmt
    pkgs.shellcheck
    pkgs.stylua
  ];
  text = ''
    root=$(git rev-parse --show-toplevel)
    cd "$root"

    mapfile -t stagedNix < <(git diff --cached --name-only --diff-filter=ACMR -- '*.nix')
    mapfile -t stagedLua < <(git diff --cached --name-only --diff-filter=ACMR -- '*.lua')
    mapfile -t stagedRs < <(git diff --cached --name-only --diff-filter=ACMR -- '*.rs')
    mapfile -t stagedSh < <(git diff --cached --name-only --diff-filter=ACMR -- '*.sh')

    if [ ''${#stagedNix[@]} -eq 0 ] && [ ''${#stagedLua[@]} -eq 0 ] && [ ''${#stagedRs[@]} -eq 0 ] && [ ''${#stagedSh[@]} -eq 0 ]; then
      exit 0
    fi

    fail=0

    if [ ''${#stagedNix[@]} -gt 0 ]; then
      alejandra --check "''${stagedNix[@]}" || fail=1
      statix check . || fail=1
      deadnix --fail "''${stagedNix[@]}" || fail=1
    fi

    if [ ''${#stagedLua[@]} -gt 0 ]; then
      stylua --check "''${stagedLua[@]}" || fail=1
    fi

    if [ ''${#stagedRs[@]} -gt 0 ]; then
      rustfmt --edition 2021 --check "''${stagedRs[@]}" || fail=1
    fi

    if [ ''${#stagedSh[@]} -gt 0 ]; then
      shellcheck -s bash -e SC2154 "''${stagedSh[@]}" || fail=1
    fi

    if [ "$fail" -ne 0 ]; then
      echo
      echo "pre-commit failed. Run 'nix fmt' and fix the reports above, then stage again."
      exit 1
    fi
  '';
}
