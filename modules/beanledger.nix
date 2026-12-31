{ config, lib, pkgs, ... }:
let
  inherit (lib) mkEnableOption mkIf mkOption types;
  cfg = config.services.beanledgerHost;
  backupScript = pkgs.writeShellApplication {
    name = "beanledger-postgres-backup";
    runtimeInputs = [ pkgs.coreutils config.services.postgresql.package pkgs.restic ];
    text = builtins.readFile ../backup-postgres.sh;
  };
in {
  options.services.beanledgerHost = {
    enable = mkEnableOption "the dedicated BeanLedger application host";
    startOnBoot = mkEnableOption "starting BeanLedger automatically after the database has been prepared";
    domain = mkOption { type = types.str; description = "Public application hostname."; };
    release = mkOption {
      type = types.path;
      description = "Pinned, unpacked BeanLedger release containing build and migrations.";
    };
    mailEnvironmentFile = mkOption {
      type = types.str;
      default = "/run/secrets/beanledger-mail.env";
      description = "Root-readable systemd environment file containing MAIL_TRANSPORT, MAIL_FROM and the SMTP connection settings.";
    };
    backup = {
      enable = mkEnableOption "scheduled off-site BeanLedger database backups";
      environmentFile = mkOption {
        type = types.str;
        default = "/run/secrets/beanledger-backup.env";
        description = "Root-readable systemd environment file with RESTIC_REPOSITORY and backend credentials.";
      };
      passwordFile = mkOption {
        type = types.str;
        default = "/run/secrets/beanledger-restic-password";
        description = "Root-readable Restic password file, passed as a systemd credential.";
      };
      schedule = mkOption { type = types.str; default = "*-*-* 02:30:00 UTC"; };
    };
  };

  config = mkIf cfg.enable {
    assertions = [{
      assertion = cfg.domain != "" && builtins.match "[A-Za-z0-9.-]+" cfg.domain != null;
      message = "services.beanledgerHost.domain must be a hostname";
    }];

    users.users.beanledger = { isSystemUser = true; group = "beanledger"; };
    users.groups.beanledger = {};
    services.postgresql = {
      enable = true;
      package = pkgs.postgresql_18;
      ensureDatabases = [ "beanledger" ];
      ensureUsers = [{ name = "beanledger"; ensureDBOwnership = true; }];
    };
    services.caddy = {
      enable = true;
      virtualHosts.${cfg.domain}.extraConfig = ''
        reverse_proxy 127.0.0.1:3004
      '';
    };
    networking.firewall.allowedTCPPorts = [ 80 443 ];

    systemd.services.beanledger = {
      description = "BeanLedger";
      wantedBy = lib.optionals cfg.startOnBoot [ "multi-user.target" ];
      after = [ "network.target" "postgresql.service" ];
      requires = [ "postgresql.service" ];
      environment = {
        DATABASE_URL = "postgresql:///beanledger?host=/run/postgresql";
        HOST = "127.0.0.1";
        PORT = "3004";
        # Caddy is the only proxy. Use the address it records for rate limits.
        ADDRESS_HEADER = "X-Forwarded-For";
        XFF_DEPTH = "1";
        NODE_ENV = "production";
        # CSV imports allow 2 MiB plus JSON escaping and metadata.
        BODY_SIZE_LIMIT = "5M";
        ORIGIN = "https://${cfg.domain}";
      };
      # Match Pond: migrate the pinned release before starting the application.
      preStart = ''
        echo "Running database migrations..."
        cd ${cfg.release}
        ${pkgs.nodejs_22}/bin/node scripts/migrate.js
      '';
      serviceConfig = {
        User = "beanledger";
        Group = "beanledger";
        WorkingDirectory = cfg.release;
        ExecStart = "${pkgs.nodejs_22}/bin/node ${cfg.release}/build";
        EnvironmentFile = cfg.mailEnvironmentFile;
        Restart = "on-failure";
        RestartSec = 5;
        NoNewPrivileges = true;
      };
    };

    systemd.services.beanledger-backup = mkIf cfg.backup.enable {
      description = "Back up BeanLedger PostgreSQL to Restic";
      requires = [ "postgresql.service" ];
      after = [ "postgresql.service" "network-online.target" ];
      wants = [ "network-online.target" ];
      environment = { PGDATABASE = "beanledger"; PGUSER = "postgres"; };
      serviceConfig = {
        Type = "oneshot";
        User = "postgres";
        EnvironmentFile = cfg.backup.environmentFile;
        LoadCredential = "restic-password:${cfg.backup.passwordFile}";
        ExecStart = pkgs.writeShellScript "run-beanledger-backup" ''
          export RESTIC_PASSWORD_FILE="$CREDENTIALS_DIRECTORY/restic-password"
          exec ${backupScript}/bin/beanledger-postgres-backup
        '';
      };
    };
    systemd.timers.beanledger-backup = mkIf cfg.backup.enable {
      wantedBy = [ "timers.target" ];
      timerConfig = { OnCalendar = cfg.backup.schedule; Persistent = true; };
    };
  };
}
