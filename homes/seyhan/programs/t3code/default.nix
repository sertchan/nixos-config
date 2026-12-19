{
  lib,
  pkgs,
  ...
}: let
  inherit (lib.meta) getExe;
  inherit (pkgs) t3code;
  inherit (t3code) unwrapped;
  node = pkgs.nodejs_26;
  agy = getExe pkgs.antigravity-cli;

  patched =
    pkgs.runCommand unwrapped.name {
      inherit (unwrapped) meta passthru pname version;
      nativeBuildInputs = [node pkgs.makeBinaryWrapper];
    } ''
      original=${unwrapped}/libexec/t3code
      root="$out/libexec/t3code"
      desktop="$root/apps/desktop"
      server="$root/apps/server"
      dist="$server/dist"
      mkdir -p "$desktop" "$dist"
      ln -s ${unwrapped}/share "$out/share"
      ln -s "$original/node_modules" "$root/"
      ln -s "$original/apps/desktop/"{node_modules,prod-resources} "$desktop/"
      cp -r "$original/apps/desktop/"{dist-electron,package.json} "$desktop/"
      ln -s "$original/apps/server/node_modules" "$server/"
      ln -s "$original/apps/server/dist/"{client,*.map} "$dist/"
      cp "$original/apps/server/dist/"*.mjs "$dist/"
      cp ${./usage.mjs} "$dist/usage.mjs"
      cp ${./usage.test.mjs} "$dist/usage.test.mjs"
      node --test "$dist/usage.test.mjs"
      rm "$dist/usage.test.mjs"

      runtime=$(grep -lF "const makeAntigravityUsageProbe =" "$dist"/runtimeLayer-*.mjs)
      substituteInPlace "$runtime" \
        --replace-fail 'const makeAntigravityUsageProbe =' 'import { readAgyUsage } from "./usage.mjs";
          const makeAntigravityUsageProbe =' \
        --replace-fail 'const usage = yield* makeAntigravityUsageProbe({' \
          'const usage = yield* makeAntigravityUsageProbe({ instanceId, binaryPath: settings.binaryPath,' \
        --replace-fail 'if (!(yield* fs.exists(tokenPath))) {' \
          'if (!(yield* fs.exists(tokenPath))) {
            if (input.instanceId === "antigravity" && input.authMethod === "oauth-personal" && input.binaryPath) {
              const summary = yield* tryPromise(() => readAgyUsage(input.binaryPath, "${agy}"));
              if (summary) {
                cached = undefined;
                const windows = summaryWindows(summary, Date.parse(checkedAt));
                if (windows.length) return makeUsageLimits({ checkedAt, windows });
              }
            }'
      node --check "$runtime"
      makeWrapper ${getExe node} "$out/bin/t3" --add-flags "$dist/bin.mjs"
      makeWrapper ${getExe pkgs.electron_44} "$out/bin/t3code-desktop" --add-flags "$desktop" --inherit-argv0
    '';
in {
  programs.t3code = {
    enable = true;
    package = t3code.override {
      t3code-unwrapped = patched;
      t3code-resource-monitor = t3code.resourceMonitor;
    };
  };
}
