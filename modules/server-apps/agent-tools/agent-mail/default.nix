{ config, lib, ... }:

let
  inherit (config.my) server;
  inherit (server.storage) appData;
  agentMailRoot = "${appData.root}/agent-mail";
  agentMailPort = config.my.serverApps.agentTools.agentMail.port;
in
{
  options.my.serverApps.agentTools.agentMail.port = lib.mkOption {
    type = lib.types.port;
    default = 8765;
    description = "TCP port serving the Agent Mail HTTP endpoint.";
  };

  virtualisation.oci-containers.containers.agent-mail = {
    image = "ghcr.io/dicklesworthstone/mcp_agent_mail_rust:latest";
    cmd = [
      "serve"
      "--no-tui"
    ];
    environment = {
      HTTP_HOST = "0.0.0.0";
      HTTP_PORT = toString agentMailPort;
      HTTP_ALLOWED_HOSTS = "${server.lan.serverIp},${config.networking.hostName}.home";
      HTTP_ALLOW_LOCALHOST_UNAUTHENTICATED = "true";
    };
    volumes = [ "${agentMailRoot}:/data" ];
    extraOptions = [ "--network=host" ];
  };

  systemd.tmpfiles.rules = [
    "d ${agentMailRoot} 0700 agent-tools agent-tools - -"
  ];

  networking.firewall.interfaces.${server.lan.interface}.allowedTCPPorts = [ agentMailPort ];
}
