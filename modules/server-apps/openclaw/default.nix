{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (config.my) networking server;
  inherit (config.my.users) primary;
  gatewayPort = 18789;
  # Isolated widget sandbox host (defaults to the gateway port + 1).
  sandboxPort = gatewayPort + 1;
  ollamaPort = config.my.services.ollama.port;
  internalTlsDir = "${server.secretsDir}/internal-tls";
  openclawTlsCert = "${internalTlsDir}/${networking.serverHost}.crt";
  openclawTlsKey = "${internalTlsDir}/${networking.serverHost}.key";
  openclawUser = "openclaw";
  openclawStateDir = "${server.storage.appData.root}/openclaw";
  openclawConfigFile = "${openclawStateDir}/openclaw.json";
  openclawStateDirPath = "(?:${lib.strings.escapeRegex openclawStateDir}|\\$(?:OPENCLAW_STATE_DIR|\\{OPENCLAW_STATE_DIR\\})|~|\\$(?:HOME|\\{HOME\\}))";
  secretsName = lib.strings.escapeRegex (baseNameOf config.my.secretsDir);
  secretsSshPath = "(?:^|[/\\s'\"=:])${secretsName}/ssh\\b";
  elevationKeyName = "[A-Za-z0-9._-]+-sudo(?:\\.pub)?\\b";
  secretsPath = "(?:^|[/\\s'\"=:])${secretsName}(?:/|(?![A-Za-z0-9_.-]))";
  openclawConfigName = lib.strings.escapeRegex (baseNameOf openclawConfigFile);
  openclawConfigPath = "(?:${lib.strings.escapeRegex openclawConfigFile}|~/${openclawConfigName}|\\$(?:HOME|\\{HOME\\})/${openclawConfigName}|\\$(?:OPENCLAW_CONFIG_PATH|\\{OPENCLAW_CONFIG_PATH\\}))(?![A-Za-z0-9_.-])";
  openclawControlFile = "(?:^|[/\\s'\"=:>])${openclawConfigName}\\b";

  openclawPackage = pkgs.openclaw-gateway;

  githubSecret = "${server.secretsDir}/github-self-hosted-agents.env";
  agentToolsSecret = "${server.secretsDir}/openclaw-agent-tools.env";
  sshKeySecret = "${server.secretsDir}/openclaw-ssh-ed25519";
  sshCredentialName = "openclaw-ssh-identity";
  sshCredential = "/run/credentials/openclaw-gateway.service/${sshCredentialName}";
  openclawSshConfig = pkgs.writeText "openclaw-ssh-config" ''
    Host * !github.com !ssh.github.com
      IdentityFile ${sshCredential}
      IdentitiesOnly yes
      ForwardAgent no
      StrictHostKeyChecking accept-new
  '';
  primaryHome = "${primary.homeRoot}/${primary.name}";
  mappedHome = "/run/openclaw-home";

  openclawSecrets = [
    "${server.secretsDir}/openclaw.env"
    "${server.secretsDir}/server-ai.env"
    "${server.secretsDir}/server-zdr-openrouter.env"
    "${server.secretsDir}/server-deepseek-openrouter.env"
    "${server.secretsDir}/server-free-openrouter.env"
    "${server.secretsDir}/server-openai-openrouter.env"
    githubSecret
    agentToolsSecret
  ];

  appDataGroup = server.storage.appData.group.name;
  approvalRulesJson = pkgs.writeText "agent-approval-patterns.json" (
    builtins.toJSON {
      rules = config.my.serverApps.openclaw.approvalRules;
      families = config.my.serverApps.openclaw.approvalFamilyRules;
      scratch = {
        root = "${openclawStateDir}/scratch";
        host_cwd = "${openclawStateDir}/workspace";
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
    cp -r ${./approval-policy}/. "$out/"
    cp ${approvalRulesJson} "$out/patterns.json"
  '';
in
{
  options.my.serverApps.openclaw.approvalRules = lib.mkOption {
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
        "${openclawStateDirPath}(?!/(?:cache|logs|workspace)(?:/|$))(?:/|(?![A-Za-z0-9_.-]))"
      ];
      "OpenClaw control-state edits" = [
        "\\bopenclaw(?:-gateway)?\\b[^\\n;|&]*\\b(?:config\\s+set|approvals)\\b"
        openclawConfigPath
        openclawControlFile
      ];
    };
    description = "Approval rules keyed by a label; values are regular expressions matching hooked tool arguments that require explicit manual approval.";
  };

  options.my.serverApps.openclaw.approvalFamilyRules = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Approval rule labels eligible for reusable session approval within a working directory.";
  };

  services.openclaw-gateway = {
    enable = true;
    package = openclawPackage;
    port = gatewayPort;
    user = openclawUser;
    group = appDataGroup;
    stateDir = openclawStateDir;
    configFile = openclawConfigFile;

    environment = {
      OPENCLAW_NIX_MODE = "0";
      GIT_CONFIG_SYSTEM = import ../agent-git-config.nix { inherit config lib pkgs; };
      GIT_CONFIG_COUNT = "2";
      GIT_CONFIG_KEY_0 = "url.https://github.com/.insteadOf";
      GIT_CONFIG_VALUE_0 = "git@github.com:";
      GIT_CONFIG_KEY_1 = "credential.https://github.com.helper";
      GIT_CONFIG_VALUE_1 = "!${pkgs.gh}/bin/gh auth git-credential";

      # Config writes replace symlinks, so use the app-owned file directly.
      OPENCLAW_CONFIG_PATH = openclawConfigFile;
    };

    environmentFiles = openclawSecrets;
    execStartPre = [ "${openclawPackage}/bin/openclaw config validate" ];

    servicePath = with pkgs; [
      claude-code
      curl
      docker
      gh
      git
      jq
      nh
      nodejs_24
      openssh
      python3
      rsync
      systemd
    ];
  };

  environment.etc."openclaw/openclaw.json".mode = lib.mkForce "direct-symlink";

  systemd.services.openclaw-gateway = {
    path = lib.mkAfter [ "/run/current-system/sw" ];
    unitConfig = {
      AssertPathExists = openclawSecrets ++ [
        sshKeySecret
        openclawConfigFile
        openclawTlsCert
        openclawTlsKey
      ];
      RequiresMountsFor = [ mappedHome ];
    };
    serviceConfig = {
      BindPaths = [ "${mappedHome}:${primaryHome}" ];
      LoadCredential = [
        "${sshCredentialName}:${sshKeySecret}"
        "${networking.serverHost}.crt:${openclawTlsCert}"
        "${networking.serverHost}.key:${openclawTlsKey}"
      ];
      UMask = "0077";
    };
  };

  systemd.tmpfiles.rules = [
    "d ${openclawStateDir}/scratch 0700 ${openclawUser} ${appDataGroup} 14d"
    "d ${openclawStateDir}/.ssh 0700 ${openclawUser} ${appDataGroup} -"
    "L+ ${openclawStateDir}/.ssh/config - - - - ${openclawSshConfig}"
    "L+ ${openclawStateDir}/approval-policy - - - - ${approvalPlugin}"
  ];

  networking.firewall.interfaces.${server.lan.interface}.allowedTCPPorts = [
    gatewayPort
    sandboxPort
  ];

  # bindfs maps OpenClaw writes back to the primary user to preserve ownership.
  fileSystems.${mappedHome} = {
    device = primaryHome;
    fsType = "fuse.bindfs";
    options = [
      "map=${primary.name}/${openclawUser}"
      "create-for-user=${primary.name}"
      "create-for-group=${config.users.users.${primary.name}.group}"
    ];
  };

  services.nginx = {
    enable = true;
    recommendedProxySettings = true;

    appendHttpConfig = ''
      resolver 127.0.0.1 valid=30s ipv6=off;

      upstream openclaw_ollama {
        zone openclaw_ollama 64k;
        server ${networking.macHost}:${toString ollamaPort} resolve;
      }

      server {
        listen 127.0.0.1:${toString ollamaPort};
        server_name ollama-proxy;

        location / {
          proxy_pass http://openclaw_ollama;
          proxy_connect_timeout 2s;
          proxy_read_timeout 300s;
          proxy_send_timeout 300s;
          proxy_http_version 1.1;
          # A location-level proxy_set_header replaces the http-level set.
          proxy_set_header X-Real-IP $remote_addr;
          proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
          proxy_set_header X-Forwarded-Proto $scheme;
          proxy_set_header X-Forwarded-Host $host;
          proxy_set_header X-Forwarded-Server $hostname;
          proxy_set_header Connection "";
          proxy_set_header Host $host;
        }
      }
    '';
  };
}
