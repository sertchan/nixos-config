{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib.meta) getExe;
  inherit (lib.modules) mkIf;

  cfg = config.modules.services.signedUpgrade;
  bash = getExe pkgs.bash;

  upgradeCheck =
    pkgs.runCommand "signed-upgrade-test" {
      nativeBuildInputs = [pkgs.coreutils pkgs.gitMinimal pkgs.gnupg pkgs.gnused pkgs.gnugrep];
    } ''
      export HOME=$TMPDIR
      T=$TMPDIR/harness
      mkdir -p $T/fake $T/state $T/current/bin $T/owner $T/stranger
      chmod 700 $T/owner $T/stranger
      printf '#!%s\necho "nixos-rebuild $*" >>%s/log\nif [ "$1" = switch ] && [ -e %s/fail ]; then exit 1; fi\nif [ "$1" = switch ] && [ -e %s/hang ]; then sleep 600; fi\n' ${bash} $T $T $T >$T/fake/nixos-rebuild
      printf '#!%s\necho "nix-env $*" >>%s/log\n' ${bash} $T >$T/fake/nix-env
      printf '#!%s\necho "dig $*" >>%s/log\nif [ -e %s/nodns ]; then echo ";; status: SERVFAIL, id: 1"; else echo ";; status: NXDOMAIN, id: 1"; fi\n' ${bash} $T $T >$T/fake/dig
      printf '#!%s\necho "switch-to-configuration $*" >>%s/log\n' ${bash} $T >$T/current/bin/switch-to-configuration
      chmod +x $T/fake/* $T/current/bin/switch-to-configuration

      key() {
        GNUPGHOME=$1 gpg --batch --quiet --passphrase "" --quick-gen-key "$2 <$2@example.invalid>" ed25519 sign never
        GNUPGHOME=$1 gpg --batch --with-colons --list-secret-keys | grep -m 1 '^fpr' | cut -d: -f10
      }
      owner=$(key $T/owner owner)
      stranger=$(key $T/stranger stranger)
      GNUPGHOME=$T/owner gpg --batch --armor --export "$owner" >$T/owner.asc

      script=${config.system.build.signedUpgrade}/bin/signed-upgrade
      tools=$(grep '^export PATH=' $script | sed -e 's/^export PATH="//' -e 's/:\$PATH"$//' -e 's/"$//')
      sed -e "s|^export PATH=.*|export PATH=\"$T/fake:$tools\"|" \
        -e "s|/var/lib/signed-upgrade|$T/state|g" \
        -e "s|${cfg.repository}|file://$T/origin.git|" \
        -e "s|${cfg.key}|$T/owner.asc|" \
        -e "s|expected=${cfg.fingerprint}|expected=$owner|" \
        -e "s|/run/current-system|$T/current|" \
        -e "s|timeout --kill-after=[0-9]* [0-9]* nixos-rebuild|timeout --kill-after=1 2 nixos-rebuild|" \
        -e "s|^attempts=.*|attempts=2|" \
        -e "s|^retry=.*|retry=0|" $script >$T/upgrade
      chmod +x $T/upgrade
      grep -q "expected=$owner" $T/upgrade
      grep -q "timeout --kill-after=1 2 nixos-rebuild switch" $T/upgrade
      grep -q "^attempts=2$" $T/upgrade
      grep -q "^retry=0$" $T/upgrade

      git init --quiet --bare $T/origin.git
      git init --quiet -b main $T/work
      cd $T/work
      git config user.name owner
      git config user.email owner@example.invalid
      commit() {
        echo "$1" >>file
        git add file
        GNUPGHOME=$3 git -c user.signingkey="$2" commit --quiet $4 -m "$1"
        git push --quiet --force $T/origin.git HEAD:main
      }
      run() {
        if $T/upgrade >$T/out 2>&1; then echo ok; else echo refused; fi
      }
      expect() {
        if [ "$1" != "$2" ]; then
          echo "FAIL $3: wanted $1, got $2"
          cat $T/out
          exit 1
        fi
        echo "PASS $3"
      }

      commit one "$owner" $T/owner -S
      first=$(git rev-parse HEAD)
      expect ok "$(run)" "a head signed by the owner switches"
      expect "$first" "$(cat $T/state/deployed)" "the deployed commit is recorded"
      expect ok "$(run)" "the same deployed head succeeds without switching again"
      expect 1 "$(grep -c 'nixos-rebuild switch' $T/log)" "the same deployed head skips nixos-rebuild switch"
      commit two "$owner" $T/owner --no-gpg-sign
      expect refused "$(run)" "an unsigned head is refused"
      commit three "$stranger" $T/stranger -S
      expect refused "$(run)" "a head signed by another key is refused"
      git reset --quiet --hard "$first"
      commit four "$owner" $T/owner -S
      second=$(git rev-parse HEAD)
      expect ok "$(run)" "the next signed head switches"
      git push --quiet --force $T/origin.git "$first:main"
      expect refused "$(run)" "an older signed head is refused"
      git reset --quiet --hard "$second"
      commit five "$owner" $T/owner -S
      touch $T/fail
      expect refused "$(run)" "a failed switch exits nonzero"
      expect "$second" "$(cat $T/state/deployed)" "a failed switch keeps the deployed commit"
      grep -q "nix-env --profile /nix/var/nix/profiles/system --set $T/current" $T/log
      grep -q "switch-to-configuration switch" $T/log
      echo "PASS a failed switch returns to the previous system"
      rm $T/fail $T/log
      commit six "$owner" $T/owner -S
      touch $T/hang
      expect refused "$(run)" "a switch that hangs is stopped and exits nonzero"
      expect "$second" "$(cat $T/state/deployed)" "a hung switch keeps the deployed commit"
      grep -q "nix-env --profile /nix/var/nix/profiles/system --set $T/current" $T/log
      grep -q "switch-to-configuration switch" $T/log
      echo "PASS a hung switch returns to the previous system"
      rm $T/hang $T/log
      touch $T/nodns
      expect refused "$(run)" "a switch that leaves the resolver dead exits nonzero"
      expect "$second" "$(cat $T/state/deployed)" "a dead resolver keeps the deployed commit"
      expect 2 "$(grep -c '^dig ' $T/log)" "a dead resolver is probed the configured number of times"
      grep -q "nix-env --profile /nix/var/nix/profiles/system --set $T/current" $T/log
      grep -q "switch-to-configuration switch" $T/log
      echo "PASS a dead resolver returns to the previous system"
      rm $T/nodns $T/log
      expect ok "$(run)" "the same head switches once the resolver answers"
      expect 1 "$(grep -c '^dig ' $T/log)" "a live resolver is probed once"
      touch $out
    '';
in {
  config = mkIf cfg.enable {
    system = {
      build.signedUpgradeTest = upgradeCheck;
      checks = [upgradeCheck];
    };
  };
}
