{ config, lib, ... }:

let
  inherit (config.my) server;
  hostPort = config.my.serverApps.n8n.port;
  n8nSecret = "${server.secretsDir}/n8n.env";
in
{
  options.my.serverApps.n8n.port = lib.mkOption {
    type = lib.types.port;
    default = 5678;
    description = "Host port publishing the n8n HTTP interface.";
  };

  virtualisation.oci-containers.containers.n8n = {
    image = "docker.io/n8nio/n8n:latest";

    volumes = [ "${server.storage.appData.root}/n8n:/home/node/.n8n" ];
    ports = [ "${server.lan.serverIp}:${toString hostPort}:5678" ];

    environment = {
      GENERIC_TIMEZONE = config.time.timeZone;
      DB_SQLITE_VACUUM_ON_STARTUP = "true";
    };
    environmentFiles = [ n8nSecret ];
  };

  systemd.services.docker-n8n.unitConfig.AssertPathExists = n8nSecret;
}
