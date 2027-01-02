{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (config.my) server;
  inherit (config.my.users) primary;
  hermesUser = "hermes";
  webappPort = 9120;
  webhookPort = 8644;
  webappHost = config.my.networking.serverHost;
  internalTlsDir = "${server.secretsDir}/internal-tls";
  hermesTlsCert = "${internalTlsDir}/${webappHost}.crt";
  hermesTlsKey = "${internalTlsDir}/${webappHost}.key";
  hermesSecret = "${server.secretsDir}/hermes.env";
  githubSecret = "${server.secretsDir}/github-self-hosted-agents.env";
  agentToolsSecret = "${server.secretsDir}/hermes-agent-tools.env";
  sshKeySecret = "${server.secretsDir}/hermes-ssh-ed25519";
  primaryHome = "${primary.homeRoot}/${primary.name}";
  mappedHome = "/run/hermes-home";
  stateDir = "${server.storage.appData.root}/hermes";
  sshCredentialName = "hermes-ssh-identity";
  sshCredential = "/run/credentials/hermes-agent.service/${sshCredentialName}";
  secretsName = lib.strings.escapeRegex (baseNameOf config.my.secretsDir);
  secretsSshPath = "(?:^|[/\\s'\"=:])${secretsName}/ssh\\b";
  elevationKeyName = "[A-Za-z0-9._-]+-sudo(?:\\.pub)?\\b";

  secretsPath = "(?:^|[/\\s'\"=:])${secretsName}(?:/|(?![A-Za-z0-9_.-]))";
  hermesStateDir = config.systemd.services.hermes-agent.environment.HERMES_HOME;
  hermesStateDirPath = "(?:${lib.strings.escapeRegex hermesStateDir}|\\$(?:HERMES_HOME|\\{HERMES_HOME\\})|~/${lib.strings.escapeRegex (baseNameOf hermesStateDir)}|\\$(?:HOME|\\{HOME\\})/${lib.strings.escapeRegex (baseNameOf hermesStateDir)})";
  hermesStatePath = "${hermesStateDirPath}/(?:config\\.yaml|state\\.db|sessions|gateway)\\b";
  hermesControlFile = "(?:^|[/\\s'\"=:>])(?:config\\.yaml|state\\.db)\\b";

  hermesSshConfig = pkgs.writeText "hermes-ssh-config" ''
    Host * !github.com !ssh.github.com
      IdentityFile ${sshCredential}
      IdentitiesOnly yes
      ForwardAgent no
      StrictHostKeyChecking accept-new
  '';

  hermesPackage = pkgs.hermes-agent;

  hermesGh = pkgs.writeShellApplication {
    name = "gh";
    text = ''
      token="$(${pkgs.gnused}/bin/sed -n 's/^GH_TOKEN=//p' "$HERMES_HOME/.env" | ${pkgs.coreutils}/bin/tail -n 1)"
      if [ -z "$token" ]; then
        echo "GH_TOKEN is not provisioned in $HERMES_HOME/.env" >&2
        exit 1
      fi
      export GH_TOKEN="$token"
      exec ${pkgs.gh}/bin/gh "$@"
    '';
  };

  hermesExtraPackages =
    with pkgs;
    [
      claude-code
      curl
      docker
      jq
      nh
      openssh
      rsync
      systemd
    ]
    ++ [ hermesGh ];

  hermesServiceCli = pkgs.writeShellScriptBin "hermes-service-cli" ''
    export HOME=${lib.escapeShellArg config.systemd.services.hermes-agent.environment.HOME}
    export HERMES_HOME=${lib.escapeShellArg config.systemd.services.hermes-agent.environment.HERMES_HOME}
    export HERMES_MANAGED=${lib.escapeShellArg config.systemd.services.hermes-agent.environment.HERMES_MANAGED}
    export PATH=${lib.escapeShellArg config.systemd.services.hermes-agent.environment.PATH}
    exec ${hermesPackage}/bin/hermes "$@"
  '';

  hermesLauncher = pkgs.writeShellScriptBin "hermes-launcher" ''
    set -euo pipefail

    pid="$(${pkgs.systemd}/bin/systemctl show --property=MainPID --value hermes-agent.service)"
    if [ -z "$pid" ] || [ "$pid" = "0" ]; then
      echo "hermes-agent.service is not running" >&2
      exit 1
    fi

    nsenter=${pkgs.util-linux}/bin/nsenter
    runuser=${pkgs.util-linux}/bin/runuser
    cli=${hermesServiceCli}/bin/hermes-service-cli
    exec "$nsenter" --target "$pid" --mount --wdns="$PWD" -- "$runuser" -u ${hermesUser} -- "$cli" "$@"
  '';

  hermesCli = pkgs.writeShellScriptBin "hermes" ''
    # Keep the user's terminal colors; run0 otherwise tints the background red.
    exec ${pkgs.systemd}/bin/run0 --background= ${hermesLauncher}/bin/hermes-launcher "$@"
  '';
  approvalRulesJson = pkgs.writeText "agent-approval-patterns.json" (
    builtins.toJSON {
      rules = config.my.serverApps.hermesAgent.approvalRules;
      families = config.my.serverApps.hermesAgent.approvalFamilyRules;
      scratch = {
        root = "${stateDir}/scratch";
        host_cwd = "${stateDir}/workspace";
        bwrap = "${pkgs.bubblewrap}/bin/bwrap";
        shell = "${pkgs.bashInteractive}/bin/bash";
        path = lib.makeBinPath (
          with pkgs;
          [
            config.nix.package
            bashInteractive
            coreutils
            git
            gnugrep
            gnused
            findutils
            jq
          ]
        );
      };
    }
  );
  approvalPlugin = pkgs.runCommand "agent-approval-policy" { } ''
    mkdir -p "$out"
    cp -r ${./approval_policy}/. "$out/"
    cp ${approvalRulesJson} "$out/patterns.json"
  '';
in
{
  options.my.serverApps.hermesAgent.approvalRules = lib.mkOption {
    type = lib.types.attrsOf (lib.types.listOf lib.types.str);
    default = {
      "Remote elevation" = [
        "(?:\\bautomation@|(?:^|\\s)-l\\s*['\"]?automation\\b|\\bUser\\s*[= ]\\s*automation\\b)"
      ];
      "Merge GitHub pull request" = [
        "\\bgh\\b[^;|&\\n]*\\bpr\\s+merge\\b"
      ];
      "Elevation helpers and credential keys" = [
        "(?<![A-Za-z0-9_.-])(?:run0|sudo(?:edit)?|systemd-run|ssh-add)\\b"
        "\\bSSH_AUTH_SOCK\\s*="
        "\\bssh\\b[^\\n;|&]*(?:\\s-[A-Za-z0-9]*A[A-Za-z0-9]*(?=\\s|$)|-o\\s*ForwardAgent\\b|-o\\s*IdentityAgent\\b|ForwardAgent\\s*=|IdentityAgent\\s*=)"
        elevationKeyName
        secretsSshPath
      ];
      "Primary user secret paths" = [
        secretsPath
        "(?<![A-Za-z0-9_.-])\\.ssh(?![A-Za-z0-9_.-])"
        "${hermesStateDirPath}(?!/(?:cache|logs)(?:/|$))(?:/|(?![A-Za-z0-9_.-]))"
      ];
      "Hermes control-state edits" = [
        "\\bapprovals\\b"
        hermesStatePath
        hermesControlFile
        "\\bHERMES_HOME\\b[^\\n]*(?:config\\.yaml|state\\.db)\\b"
        "\\bhermes(?:-service-cli)?\\s+config\\s+set\\b"
      ];
    };
    description = "Approval rules keyed by a label; values are regular expressions matching hooked tool arguments that require explicit manual approval.";
  };

  options.my.serverApps.hermesAgent.approvalFamilyRules = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Approval rule labels eligible for reusable approval within a working directory. Other rules retain exact-call approval.";
  };

  services.hermes-agent = {
    enable = true;
    package = hermesPackage;
    addToSystemPackages = false;
    createUser = true;
    user = hermesUser;
    group = server.storage.appData.group.name;
    inherit stateDir;

    extraPackages = hermesExtraPackages;
    extraPlugins = [
      pkgs.advanced-delegation
      approvalPlugin
      pkgs.hermes-conduit-notifier
      pkgs.hermes-mobile-app-connector
    ];

    hermesHomeFiles = {
      "plugins/blender/plugin.json" = "${pkgs.hermes-blender}/plugin.json";
      "plugins/blender/mcp.json" = "${pkgs.hermes-blender}/mcp.json";
      "plugins/blender/LICENSE" = "${pkgs.hermes-blender}/LICENSE";
      "plugins/blender/README.md" = "${pkgs.hermes-blender}/README.md";
      "plugins/blender/VERIFICATION.md" = "${pkgs.hermes-blender}/VERIFICATION.md";
      "plugins/blender/skills/blender/SKILL.md" = "${pkgs.hermes-blender}/skills/blender/SKILL.md";
      "plugins/blender/skills/blender/references/setup.md" =
        "${pkgs.hermes-blender}/skills/blender/references/setup.md";
    };

    environment = {
      MATRIX_HOMESERVER = "https://matrix.org";
      MATRIX_USER_ID = "@joshans-bot:matrix.org";
      MATRIX_SESSION_SCOPE = "room";
      MATRIX_E2EE_MODE = "off";

      GIT_CONFIG_SYSTEM = import ../agent-git-config.nix { inherit config lib pkgs; };
      GIT_CONFIG_COUNT = "2";
      GIT_CONFIG_KEY_0 = "url.https://github.com/.insteadOf";
      GIT_CONFIG_VALUE_0 = "git@github.com:";
      GIT_CONFIG_KEY_1 = "credential.https://github.com.helper";
      GIT_CONFIG_VALUE_1 = "!${hermesGh}/bin/gh auth git-credential";
    };
    environmentFiles = [
      hermesSecret
      githubSecret
      agentToolsSecret
    ];

    mcpServers.agent-tools = {
      url = "http://127.0.0.1:${toString config.my.serverApps.agentTools.mcpGateway.port}/mcp";
      headers.Authorization = "Bearer \${HERMES_CLIENT_API_KEY}";
    };

    settings = {
      agent.clarify_timeout = 0;
      agent.coding_context = "off";
      agent.reasoning_effort = "high";
      display.conduit_proactive_boards = true;
      model = {
        provider = "opencode-go";
        default = "deepseek-v4.1-flash";
      };
      platforms.webhook = {
        enabled = true;
        extra.port = webhookPort;
      };
      platforms.push.quiet_prompts_while_active = true;
      plugins.enabled = [
        "advanced-delegation"
        "agent-approval-policy"
        "blender"
        "conduit_push"
        "hermes-mobile-app-connector"
      ];
      toolsets = [ "all" ];
      memory = {
        memory_char_limit = 20000;
        user_char_limit = 20000;
      };
      web = {
        extract_backend = "exa";
      };
      webapp = {
        enabled = true;
        host = "127.0.0.1";
        port = webappPort;
        public_url = "https://${webappHost}";
      };
    };
  };

  services.nginx = {
    enable = true;
    recommendedProxySettings = true;
    virtualHosts."hermes-webapp" = {
      serverName = webappHost;
      onlySSL = true;
      listen = [
        {
          addr = "127.0.0.1";
          port = 443;
          ssl = true;
        }
        {
          addr = server.lan.serverIp;
          port = 443;
          ssl = true;
        }
      ];
      sslCertificate = "/run/credentials/nginx.service/${webappHost}.crt";
      sslCertificateKey = "/run/credentials/nginx.service/${webappHost}.key";
      extraConfig = ''
        client_max_body_size 512m;
      '';
      locations."/" = {
        proxyPass = "http://127.0.0.1:${toString webappPort}";
        proxyWebsockets = true;
        extraConfig = ''
          proxy_buffering off;
          proxy_request_buffering off;
          proxy_read_timeout 3600s;
          proxy_send_timeout 3600s;
        '';
      };
    };
  };

  systemd.services.nginx = {
    unitConfig.AssertPathExists = [
      hermesTlsCert
      hermesTlsKey
    ];
    serviceConfig.LoadCredential = [
      "${webappHost}.crt:${hermesTlsCert}"
      "${webappHost}.key:${hermesTlsKey}"
    ];
  };

  systemd.services.hermes-agent.path = lib.mkAfter [ "/run/current-system/sw" ];

  environment.systemPackages = [ hermesCli ];

  # Hermes rejects a group-writable HERMES_HOME when the owning group is
  # shared. Keep the control home group-readable but not group-writable while
  # the workspace remains shared through the app-data group.
  systemd.tmpfiles.settings."10-hermes-home"."${stateDir}/.hermes".a = {
    argument = "u::rwx,g::r-x,o::---,d:u::rwx,d:g::r-x,d:o::---";
  };

  systemd.tmpfiles.rules = [
    "d ${stateDir}/scratch 0700 ${hermesUser} ${server.storage.appData.group.name} 14d"
    "d ${stateDir}/.ssh 0700 ${hermesUser} ${server.storage.appData.group.name} -"
    "L+ ${stateDir}/.ssh/config - - - - ${hermesSshConfig}"
  ];

  networking.firewall.interfaces.${server.lan.interface}.allowedTCPPorts = [
    443
    webhookPort
  ];

  fileSystems.${mappedHome} = {
    device = primaryHome;
    fsType = "fuse.bindfs";
    options = [
      "map=${primary.name}/${hermesUser}"
      "create-for-user=${primary.name}"
      "create-for-group=${config.users.users.${primary.name}.group}"
    ];
  };

  systemd.services.hermes-agent = {
    restartTriggers = [
      (builtins.toJSON config.services.hermes-agent.settings.webapp)
      (builtins.toJSON config.services.hermes-agent.settings.platforms)
    ];

    # Keep runtime settings writes (including the approval mode) editable from the app.
    environment.HERMES_MANAGED = lib.mkForce "false";

    unitConfig = {
      AssertPathExists = [
        hermesSecret
        githubSecret
        agentToolsSecret
        sshKeySecret
      ];
      RequiresMountsFor = [ mappedHome ];
    };

    serviceConfig = {
      BindPaths = [ "${mappedHome}:${primaryHome}" ];
      LoadCredential = [ "${sshCredentialName}:${sshKeySecret}" ];
      NoNewPrivileges = lib.mkForce false;
      ProtectSystem = lib.mkForce false;
    };
  };
}
