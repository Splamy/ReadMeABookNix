{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.readmeabook;
  stateDir = "/var/lib/readmeabook";
  app = "${cfg.package}/share/readmeabook";
  redisCfg = config.services.redis.servers.readmeabook;
  psql = "${config.services.postgresql.package}/bin/psql";
  prisma = "${pkgs.prisma_6}/bin/prisma";
  schema = "${app}/prisma/schema.prisma";

  # What upstream's docker entrypoint does before starting the server
  preStart = pkgs.writeShellScript "readmeabook-pre-start" ''
    set -eu
    secrets=${stateDir}/config/.secrets
    if [ ! -f "$secrets" ]; then
      umask 077
      gen() { ${lib.getExe pkgs.openssl} rand -base64 32; }
      cat > "$secrets" <<EOS
    JWT_SECRET="$(gen)"
    JWT_REFRESH_SECRET="$(gen)"
    CONFIG_ENCRYPTION_KEY="$(gen)"
    EOS
    fi

    ${prisma} db push --schema ${schema} --skip-generate --accept-data-loss

    for f in ${app}/prisma/data-migrations/*.sql; do
      name=$(basename "$f")
      ran=$(${psql} "$DATABASE_URL" -tA -v name="$name" <<< "SELECT 1 FROM _data_migrations WHERE name = :'name' LIMIT 1;")
      [ "$ran" = 1 ] && continue
      echo "Running data migration $name"
      ${prisma} db execute --schema ${schema} --file "$f"
      ${psql} "$DATABASE_URL" -v ON_ERROR_STOP=1 -v name="$name" <<< "INSERT INTO _data_migrations (name) VALUES (:'name');"
    done
  '';
in {
  options.services.readmeabook = {
    enable = lib.mkEnableOption "ReadMeABook";
    package = lib.mkOption {
      type = lib.types.package;
      description = "ReadMeABook package to use.";
    };
    user = lib.mkOption {
      type = lib.types.str;
      default = "readmeabook";
      description = "User to run ReadMeABook as. Also the postgres role and database name.";
    };
    group = lib.mkOption {
      type = lib.types.str;
      default = "readmeabook";
      description = "Group to run ReadMeABook as.";
    };
    port = lib.mkOption {
      type = lib.types.port;
      default = 3030;
      description = "Port the web interface listens on.";
    };
    host = lib.mkOption {
      type = lib.types.str;
      default = "0.0.0.0";
      description = "Address the web interface listens on, passed as `HOSTNAME`.";
    };
    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Open the web interface port in the firewall.";
    };
    publicUrl = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "https://readmeabook.example.com";
      description = "Externally reachable URL, passed as `PUBLIC_URL` (used for OAuth callbacks and links).";
    };
  };

  config = lib.mkIf cfg.enable {
    users.users = lib.mkIf (cfg.user == "readmeabook") {
      readmeabook = {
        isSystemUser = true;
        inherit (cfg) group;
      };
    };
    users.groups = lib.mkIf (cfg.group == "readmeabook") {readmeabook = {};};

    networking.firewall.allowedTCPPorts = lib.mkIf cfg.openFirewall [cfg.port];

    services.postgresql = {
      enable = true;
      ensureDatabases = [cfg.user];
      ensureUsers = [
        {
          name = cfg.user;
          ensureDBOwnership = true;
        }
      ];
    };

    services.redis.servers.readmeabook = {
      enable = true;
      # unix socket only
      port = 0;
    };

    systemd.services.readmeabook = {
      description = "ReadMeABook";
      wantedBy = ["multi-user.target"];
      after = ["network.target" "postgresql-setup.service" "redis-readmeabook.service"];
      requires = ["postgresql-setup.service" "redis-readmeabook.service"];
      # openssl: lets prisma detect the libssl version
      path = [pkgs.ffmpeg-headless pkgs.openssl];

      environment = {
        # Peer auth over the unix socket
        DATABASE_URL = "postgresql://${cfg.user}@localhost:${toString config.services.postgresql.settings.port}/${cfg.user}?host=/run/postgresql";
        # ioredis and bull both merge query params into their options
        REDIS_URL = "redis://localhost?path=${redisCfg.unixSocket}";
        PORT = toString cfg.port;
        HOSTNAME = cfg.host;
        TEMP_DIR = "/tmp/readmeabook";
        PRISMA_SCHEMA_ENGINE_BINARY = "${pkgs.prisma-engines_6}/bin/schema-engine";
      } // lib.optionalAttrs (cfg.publicUrl != null) {
        PUBLIC_URL = cfg.publicUrl;
      };

      serviceConfig = {
        User = cfg.user;
        Group = cfg.group;
        SupplementaryGroups = [redisCfg.group];
        StateDirectory = ["readmeabook/config" "readmeabook/cache" "readmeabook/next-cache"];
        StateDirectoryMode = "0750";
        EnvironmentFile = "-${stateDir}/config/.secrets";
        ExecStartPre = preStart;
        ExecStart = lib.getExe cfg.package;
        Restart = "on-failure";

        # Upstream hardcodes the container paths /app/config and /app/cache
        TemporaryFileSystem = "/app";
        BindPaths = [
          "${stateDir}/config:/app/config"
          "${stateDir}/cache:/app/cache"
          "${stateDir}/next-cache:${app}/.next/cache"
        ];
        PrivateTmp = true;
        NoNewPrivileges = true;
      };
    };
  };
}
