{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib.attrsets) mapAttrs;
  inherit (lib.modules) mkDefault mkIf;
  inherit (lib.options) literalExpression mkEnableOption mkOption;
  inherit (lib.strings) concatStringsSep;
  inherit (lib.types) attrsOf ints listOf port str submodule;

  cfg = config.modules.services.openssh;

  revision =
    if config.system.configurationRevision != null
    then config.system.configurationRevision
    else "unknown";

  webJailType = submodule {
    options = {
      unit = mkOption {
        type = str;
        description = "Systemd service name matched in the journal";
      };

      regexes = mkOption {
        type = listOf str;
        description = "Fail2ban failregex lines joined as multiline INI continuations";
      };

      maxretry = mkOption {
        type = ints.positive;
        default = 5;
        description = "Failed attempts before banning the client address";
      };
    };
  };

  mkJournalWebJail = _: jail: {
    filter.Definition = {
      failregex = concatStringsSep "\n    " jail.regexes;
      ignoreregex = "";
    };
    settings = {
      journalmatch = "_SYSTEMD_UNIT=${jail.unit}.service";
      inherit (jail) maxretry;
      port = "http,https";
      protocol = "tcp,udp";
    };
  };
in {
  options.modules.services.openssh = {
    enable = mkEnableOption "hardened OpenSSH daemon with socket activation and fail2ban";

    port = mkOption {
      type = port;
      default = 22;
      description = "TCP port sshd listens on";
    };

    fail2ban = {
      enable =
        mkEnableOption "fail2ban intrusion prevention for SSH and web jails"
        // {
          default = cfg.enable;
          defaultText = literalExpression "config.modules.services.openssh.enable";
        };

      webJails = mkOption {
        type = attrsOf webJailType;
        default = {};
        description = "QUIC-aware systemd journal jails banning both TCP and UDP on HTTP and HTTPS";
      };
    };
  };

  config = mkIf cfg.enable {
    environment.systemPackages = [pkgs.ghostty.terminfo];

    services = {
      openssh = {
        enable = true;
        startWhenNeeded = mkDefault true;
        openFirewall = mkDefault true;
        ports = [cfg.port];
        enableRecommendedAlgorithms = false;

        settings = {
          AuthenticationMethods = "publickey";
          Banner = toString (
            pkgs.writeText "ssh-banner" ''
              Connected to ${config.system.name} @ ${revision}
            ''
          );
          Ciphers = [
            "aes256-gcm@openssh.com"
            "aes128-gcm@openssh.com"
            "aes256-ctr"
            "aes192-ctr"
            "aes128-ctr"
          ];
          ClientAliveCountMax = 5;
          ClientAliveInterval = 60;
          KbdInteractiveAuthentication = false;
          KexAlgorithms = [
            "mlkem768x25519-sha256"
            "sntrup761x25519-sha512"
            "sntrup761x25519-sha512@openssh.com"
            "ecdh-sha2-nistp384"
          ];
          Macs = [
            "hmac-sha2-512-etm@openssh.com"
            "hmac-sha2-256-etm@openssh.com"
            "umac-128-etm@openssh.com"
          ];
          PasswordAuthentication = false;
          PerSourceMaxStartups = 1;
          PerSourceNetBlockSize = "32:128";
          PermitRootLogin = "no";
          PubkeyAuthentication = true;
          UseDns = false;
          UsePAM = false;
          X11Forwarding = false;
        };
      };

      fail2ban = mkIf cfg.fail2ban.enable {
        enable = true;
        maxretry = 5;
        ignoreIP = [
          "10.0.0.0/8"
          "100.64.0.0/10"
          "192.168.0.0/16"
        ];
        bantime-increment = {
          enable = true;
          maxtime = "192h";
          multipliers = "4 8 16 32 64 128 256 512 1024 2048";
          overalljails = true;
          rndtime = "12m";
        };
        jails =
          {
            sshd.settings.mode = "aggressive";
          }
          // mapAttrs mkJournalWebJail cfg.fail2ban.webJails;
      };
    };
  };
}
