{config, ...}: let
  inherit (config.xdg) cacheHome configHome dataHome stateHome;
in {
  home = {
    preferXdgDirectories = true;
    sessionVariables = {
      LESSHISTFILE = "${stateHome}/less/history";
      NODE_REPL_HISTORY = "${dataHome}/node_repl_history";
      NPM_CONFIG_CACHE = "${cacheHome}/npm";
      NPM_CONFIG_INIT_MODULE = "${configHome}/npm/config/npm-init.js";
      NPM_CONFIG_TMP = "/run/user/$UID/npm";
      PYTHON_HISTORY = "${stateHome}/python_history";
      SQLITE_HISTORY = "${stateHome}/sqlite_history";
      _JAVA_OPTIONS = "-Djava.util.prefs.userRoot=${configHome}/java";
    };
  };

  xdg.enable = true;
}
