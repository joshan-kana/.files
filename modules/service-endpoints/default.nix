{ config, lib, ... }:

let
  inherit (lib) mkOption types;
in
{
  options.my.serverApps.ntfy = {
    port = mkOption {
      type = types.port;
      default = 2586;
      description = "Port used by the ntfy service for listening and client endpoints.";
    };

    cominTopic = mkOption {
      type = types.str;
      default = "comin";
      description = "Shared ntfy topic for Comin deployment events.";
    };

    url = mkOption {
      type = types.str;
      default = "http://${config.my.networking.serverHost}:${toString config.my.serverApps.ntfy.port}";
      description = "Client-facing ntfy endpoint used by infrastructure consumers; override only when a proxy or external address differs.";
    };
  };
}
