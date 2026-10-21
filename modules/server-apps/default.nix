{
  config,
  lib,
  system,
  ...
}:
let
  inherit (lib.systems.elaborate system) isLinux;
in
lib.optionalAttrs isLinux {
  options.my.server = import ./server-options.nix { inherit config lib; };

  /**
    Controlled agent tooling exposed from the server.
  */
  agentTools = import ./agent-tools;

  /**
    Gitea Git hosting service.
  */
  gitea = import ./gitea;

  /**
    Private unified home dashboard.
  */
  homeDashboard = import ./home-dashboard;

  /**
    Native Home Assistant service.
  */
  homeAssistant = import ./home-assistant;

  /**
    Hermes Agent service.
  */
  hermesAgent = import ./hermes-agent;

  /**
    Native Immich media service.
  */
  immich = import ./immich;

  /**
    Private Jellyfin media service.
  */
  jellyfin = import ./jellyfin;

  /**
    Matrix bridge services.
  */
  matrix = import ./matrix;

  /**
    Native Matter Server service.
  */
  matterServer = import ./matter-server;

  /**
    n8n workflow automation service.
  */
  n8n = import ./n8n;

  /**
    niks3 S3-backed binary cache service.
  */
  niks3 = import ./niks3;

  /**
    Private ntfy event-bus service.
  */
  ntfy = import ./ntfy;

  /**
    Authenticated external-event webhook ingress.
  */
  webhook = import ./webhook;

  /**
    OneDev source hosting service.
  */
  onedev = import ./onedev;

  /**
    Native OpenClaw gateway service.
  */
  openclaw = import ./openclaw;

  /**
    Open WebUI service.
  */
  openWebui = import ./open-webui;

  /**
    Native Paperless-ngx document service.
  */
  paperless = import ./paperless;

  /**
    Native media discovery and download services.
  */
  servarr = import ./servarr;

  /**
    PostgreSQL database infrastructure shared by server applications.
  */
  postgresql = import ./postgresql;
}
