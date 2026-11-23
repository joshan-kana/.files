{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  inherit (config.my) server;
  inherit (config.my.users) primary;
  gateway = "chatgpt-shell-access";
  stateRoot = "${server.storage.appData.root}/chatgpt-shell-gateway";
  operatorStateRoot = "${server.storage.appData.root}/chatgpt-shell-operator-secure";
  approvalRoot = "/run/chatgpt-shell-approvals";
  inherit (config.systemd.services) agent-workspaces;
  tunnelSecret = "${server.secretsDir}/chatgpt-shell-tunnel.env";
  githubSecret = "${server.secretsDir}/github-self-hosted-agents.env";
  knownHostsFile = "${config.users.users.${primary.name}.home}/.ssh/known_hosts";
  remoteAuthAgentSocket = "/run/${gateway}/remote-sudo-agent.sock";

  defaultPolicy = {
    commands = "automatic";
    elevation = "automatic";
  };
  remoteTargets = {
    mac = {
      sshTarget = "${inputs.self.darwinConfigurations.mac.config.my.users.primary.name}@mac.home";
      credential = "${server.secretsDir}/chatgpt-shell-mac";
      shell = "/bin/zsh";
      execution = "ssh";
      elevation = "deny";
      policy = {
        commands = "ask";
        elevation = "deny";
      };
    };
    nixos-arm-parallels = {
      sshTarget = "${inputs.self.nixosConfigurations.nixos-arm-parallels.config.my.users.primary.name}@nixos-arm-parallels.home";
      credential = "${server.secretsDir}/chatgpt-shell-nixos-arm-parallels";
      shell = "/run/current-system/sw/bin/bash";
      execution = "systemd-user";
      elevation = "run0";
      elevationCredential = "${server.secretsDir}/nixos-arm-parallels-sudo";
      policy = defaultPolicy;
    };
  };
  remoteTargetConfig = lib.mapAttrs (name: target: {
    ssh_target = target.sshTarget;
    credential = "chatgpt-shell-${name}";
    inherit (target) shell execution elevation;
  }) remoteTargets;
  run0Targets = lib.filterAttrs (_: target: target.elevation == "run0") remoteTargets;
  policyDefaults = pkgs.writeText "chatgpt-shell-policies.json" (
    builtins.toJSON (
      lib.mapAttrs (_: target: target.policy) remoteTargets
      // {
        "${config.networking.hostName}" = defaultPolicy;
      }
    )
  );
  approvalCommand = pkgs.writeShellScriptBin "chatgpt-shell-approval" ''
    export CHATGPT_SHELL_APPROVAL_DIR=${approvalRoot}
    export CHATGPT_SHELL_STATE_DIR=${lib.escapeShellArg stateRoot}
    export CHATGPT_SHELL_OPERATOR_STATE_DIR=${lib.escapeShellArg operatorStateRoot}
    export CHATGPT_SHELL_POLICIES_FILE=${policyDefaults}
    exec ${pkgs.python3}/bin/python3 ${./.}/authorization.py "$@"
  '';
  shellPackages = agent-workspaces.path;
in
{
  users.groups.${gateway} = { };
  users.users.${gateway} = {
    isSystemUser = true;
    group = gateway;
    home = stateRoot;
  };

  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id === "org.freedesktop.systemd1.manage-units" && subject.user === "${gateway}")
        return polkit.Result.YES;
    });
  '';

  environment.systemPackages = [
    approvalCommand
  ];

  services.logrotate.settings.chatgpt-shell-access = {
    files = [ "${stateRoot}/events.jsonl" ];
    frequency = "weekly";
    rotate = 8;
    compress = true;
    missingok = true;
    notifempty = true;
    su = "${gateway} ${gateway}";
  };

  systemd.tmpfiles.rules = [
    "a+ ${server.storage.appData.root} - - - - u:${gateway}:--x"
    "d ${stateRoot} 0700 ${gateway} ${gateway} - -"
    "f ${stateRoot}/events.jsonl 0600 ${gateway} ${gateway} - -"
    "d ${operatorStateRoot} 2750 root ${gateway} - -"
    "d ${approvalRoot} 0750 root ${gateway} - -"
    "d ${approvalRoot}/pending 0700 ${gateway} ${gateway} - -"
    "d ${approvalRoot}/decisions 2750 root ${gateway} - -"
    "e ${approvalRoot}/decisions - - - 1d -"
  ];
  systemd.services.chatgpt-shell-access = {
    description = "ChatGPT shell access through OpenAI Secure MCP Tunnel";
    wantedBy = [ "multi-user.target" ];
    after = [
      "network-online.target"
      "agent-workspaces.service"
    ];
    wants = [
      "network-online.target"
      "agent-workspaces.service"
    ];

    unitConfig.RequiresMountsFor = [ stateRoot ];
    unitConfig.AssertPathExists = [
      tunnelSecret
      githubSecret
      knownHostsFile
    ]
    ++ lib.mapAttrsToList (_: target: target.credential) remoteTargets
    ++ lib.mapAttrsToList (_: target: target.elevationCredential) run0Targets;

    path = shellPackages;

    environment = {
      HEALTH_LISTEN_ADDR = "127.0.0.1:18792";
      MCP_COMMAND = "${pkgs.coreutils}/bin/env -u CONTROL_PLANE_API_KEY -u CONTROL_PLANE_TUNNEL_ID ${pkgs.chatgpt-shell-mcp-python}/bin/python3 ${./.}/chatgpt-shell-access.py";
      CHATGPT_SHELL_COMMAND_PATH = lib.makeBinPath shellPackages;
      CHATGPT_SHELL_LOCAL_HOST = config.networking.hostName;
      CHATGPT_SHELL_WORKER = agent-workspaces.serviceConfig.User;
      CHATGPT_SHELL_WORKER_ENV = builtins.toJSON agent-workspaces.environment;
      CHATGPT_SHELL_RUN0 = "${pkgs.systemd}/bin/run0";
      CHATGPT_SHELL_BASH = "${pkgs.bash}/bin/bash";
      CHATGPT_SHELL_HC = "${pkgs.herdr-core}/bin/hc";
      CHATGPT_SHELL_APPROVAL_DIR = approvalRoot;
      CHATGPT_SHELL_STATE_DIR = stateRoot;
      CHATGPT_SHELL_OPERATOR_STATE_DIR = operatorStateRoot;
      CHATGPT_SHELL_POLICIES_FILE = toString policyDefaults;
      CHATGPT_SHELL_REMOTE_AUTH_AGENT = remoteAuthAgentSocket;
      CHATGPT_SHELL_REMOTE_TARGETS = builtins.toJSON remoteTargetConfig;
    };

    serviceConfig = {
      Type = "simple";
      User = gateway;
      RuntimeDirectory = gateway;
      RuntimeDirectoryMode = "0700";
      EnvironmentFile = [
        tunnelSecret
        githubSecret
      ];
      LoadCredential =
        lib.mapAttrsToList (name: target: "chatgpt-shell-${name}:${target.credential}") remoteTargets
        ++ lib.mapAttrsToList (
          name: target: "chatgpt-shell-run0-${name}:${target.elevationCredential}"
        ) run0Targets
        ++ [ "chatgpt-shell-known-hosts:${knownHostsFile}" ];
      ExecStart = pkgs.writeShellScript "chatgpt-shell-access-start" ''
        set -euo pipefail
        rm -f "$CHATGPT_SHELL_REMOTE_AUTH_AGENT"
        ${pkgs.openssh}/bin/ssh-agent -D -a "$CHATGPT_SHELL_REMOTE_AUTH_AGENT" >/dev/null &
        for _ in $(seq 1 100); do
          [ -S "$CHATGPT_SHELL_REMOTE_AUTH_AGENT" ] && break
          sleep 0.05
        done
        [ -S "$CHATGPT_SHELL_REMOTE_AUTH_AGENT" ]
        ${lib.concatStringsSep "\n" (
          lib.mapAttrsToList (name: _: ''
            cat "$CREDENTIALS_DIRECTORY/chatgpt-shell-run0-${name}" | \
              ${pkgs.bash}/bin/bash -c \
                'SSH_AUTH_SOCK="$1" exec ${pkgs.openssh}/bin/ssh-add -' _ "$CHATGPT_SHELL_REMOTE_AUTH_AGENT"
          '') run0Targets
        )}
        exec ${pkgs.openai-tunnel-client}/bin/tunnel-client run --log.level=info --log.format=struct-text
      '';
      Restart = "always";
      RestartSec = "2s";
      UMask = "0077";
      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      ReadWritePaths = [
        stateRoot
        "${approvalRoot}/pending"
      ];
    };
  };
}
