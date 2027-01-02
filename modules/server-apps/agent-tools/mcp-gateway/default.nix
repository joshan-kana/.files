{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (config.my) server;
  mcpPort = config.my.serverApps.agentTools.mcpGateway.port;
  settings = {
    config = {
      adminAddr = "127.0.0.1:15000";
      readinessAddr = "127.0.0.1:15021";
      statsAddr = "127.0.0.1:15020";
    };
    mcp = {
      port = mcpPort;
      policies = {
        apiKey = {
          mode = "strict";
          keys = [
            {
              key = "$CHATGPT_CLIENT_API_KEY";
              metadata.client = "chatgpt";
            }
            {
              key = "$CODEX_CLIENT_API_KEY";
              metadata.client = "codex";
            }
            {
              key = "$HERMES_CLIENT_API_KEY";
              metadata.client = "hermes";
            }
            {
              key = "$OPENCLAW_CLIENT_API_KEY";
              metadata.client = "openclaw";
            }
            {
              key = "$CLAUDE_CLIENT_API_KEY";
              metadata.client = "claude";
            }
          ];
        };
        # ChatGPT's GitHub file reader and issue editor interrupt normal replies.
        # Codex retains both tools; ChatGPT uses shell access for issue writes.
        mcpAuthorization.rules = [
          ''apiKey.client != "chatgpt" || mcp.tool.target != "github" || (mcp.tool.name != "get_file_contents" && mcp.tool.name != "issue_write")''
        ];
      };
      targets = [
        {
          name = "dropbox";
          mcp.host = "https://mcp.dropbox.com/mcp";
          policies.backendAuth.key.value.file = "/run/agentgateway-dropbox/token";
        }
        {
          name = "agent-mail";
          mcp.host = "http://127.0.0.1:${toString config.my.serverApps.agentTools.agentMail.port}/mcp/";
          policies.requestHeaderModifier.set.Host = "127.0.0.1";
        }
        {
          name = "github";
          mcp.host = "https://api.githubcopilot.com/mcp/";
          # Explicitly override client-supplied feature headers to keep write calls direct.
          policies.requestHeaderModifier.set."X-MCP-Features" = "mcp_apps_disable_form_deferral";
          policies.backendAuth.key = {
            value = "$GITHUB_AUTHORIZATION";
            location.header = {
              name = "Authorization";
              prefix = "";
            };
          };
        }
        {
          name = "youtrack";
          mcp.host = "https://infrastructure.youtrack.cloud/mcp";
          policies.backendAuth.key = {
            value = "$YOUTRACK_AUTHORIZATION";
            location.header = {
              name = "Authorization";
              prefix = "";
            };
          };
        }
        {
          name = "n8n";
          mcp.host = "http://${server.lan.serverIp}:${toString config.my.serverApps.n8n.port}/mcp-server/http";
          policies.backendAuth.key = {
            value = "$N8N_AUTHORIZATION";
            location.header = {
              name = "Authorization";
              prefix = "";
            };
          };
        }
      ];
    };
  };
  configFile = (pkgs.formats.yaml { }).generate "agentgateway.yaml" settings;
  validatedConfig =
    pkgs.runCommand "agentgateway-config.yaml"
      {
        CHATGPT_CLIENT_API_KEY = "validation-placeholder";
        CODEX_CLIENT_API_KEY = "validation-placeholder";
        HERMES_CLIENT_API_KEY = "validation-placeholder";
        OPENCLAW_CLIENT_API_KEY = "validation-placeholder";
        CLAUDE_CLIENT_API_KEY = "validation-placeholder";
        GITHUB_AUTHORIZATION = "validation-placeholder";
        YOUTRACK_AUTHORIZATION = "validation-placeholder";
        N8N_AUTHORIZATION = "validation-placeholder";
      }
      ''
        # Validate the file-backed credential without requiring runtime secrets.
        printf 'validation-placeholder' > "$TMPDIR/dropbox-token"
        ${pkgs.gnused}/bin/sed "s@/run/agentgateway-dropbox/token@$TMPDIR/dropbox-token@g" ${configFile} > "$TMPDIR/agentgateway-validation.yaml"
        ${pkgs.agentgateway}/bin/agentgateway --file "$TMPDIR/agentgateway-validation.yaml" --validate-only
        cp ${configFile} "$out"
      '';
  refreshDropbox = pkgs.writeShellScript "agentgateway-dropbox-refresh" ''
    set -euo pipefail
    dir=/run/agentgateway-dropbox
    export RCLONE_CONFIG="$dir/rclone.conf"

    # Force renewal in the private copy; never change the backup credentials.
    ${pkgs.rclone}/bin/rclone config dump |
      ${pkgs.jq}/bin/jq -er '
        .dropbox.token |= (fromjson | .expiry = "1970-01-01T00:00:00Z" | tojson)
        | to_entries[] | "[\(.key)]\n" + ([.value | to_entries[] | "\(.key) = \(.value)"] | join("\n"))
      ' > "$dir/rclone.conf.next"
    mv "$dir/rclone.conf.next" "$RCLONE_CONFIG"
    ${pkgs.rclone}/bin/rclone about dropbox: --json > /dev/null
    ${pkgs.rclone}/bin/rclone config dump |
      ${pkgs.jq}/bin/jq -ej '.dropbox.token | fromjson | .access_token' > "$dir/token.next"
    mv "$dir/token.next" "$dir/token"
  '';
  start = pkgs.writeShellScript "agentgateway-start" ''
    set -euo pipefail
    export CHATGPT_CLIENT_API_KEY="$(${pkgs.gnused}/bin/sed -n 's/^MCPGATEWAY_BEARER_TOKEN=//p' "$CREDENTIALS_DIRECTORY/chatgpt-client-env")"
    : "''${CHATGPT_CLIENT_API_KEY:?MCPGATEWAY_BEARER_TOKEN is not set}"
    export CODEX_CLIENT_API_KEY="$(cat "$CREDENTIALS_DIRECTORY/codex-client-api-key")"
    export HERMES_CLIENT_API_KEY="$(${pkgs.gnused}/bin/sed -n 's/^HERMES_CLIENT_API_KEY=//p' "$CREDENTIALS_DIRECTORY/hermes-client-env")"
    : "''${HERMES_CLIENT_API_KEY:?HERMES_CLIENT_API_KEY is not set}"
    export OPENCLAW_CLIENT_API_KEY="$(${pkgs.gnused}/bin/sed -n 's/^OPENCLAW_CLIENT_API_KEY=//p' "$CREDENTIALS_DIRECTORY/openclaw-client-env")"
    : "''${OPENCLAW_CLIENT_API_KEY:?OPENCLAW_CLIENT_API_KEY is not set}"
    export CLAUDE_CLIENT_API_KEY="$(cat "$CREDENTIALS_DIRECTORY/claude-client-api-key")"
    : "''${CLAUDE_CLIENT_API_KEY:?CLAUDE_CLIENT_API_KEY is not set}"
    export GITHUB_AUTHORIZATION="$(cat "$CREDENTIALS_DIRECTORY/github-authorization")"
    export YOUTRACK_AUTHORIZATION="$(cat "$CREDENTIALS_DIRECTORY/youtrack-authorization")"
    export N8N_AUTHORIZATION="$(cat "$CREDENTIALS_DIRECTORY/n8n-authorization")"
    # Keep the backup credential untouched; refresh an isolated runtime copy.
    ${pkgs.coreutils}/bin/install -m 0600 "$CREDENTIALS_DIRECTORY/dropbox-rclone" "$RUNTIME_DIRECTORY/rclone.conf"
    ${refreshDropbox}
    exec ${pkgs.agentgateway}/bin/agentgateway --file ${validatedConfig}
  '';
in
{
  options.my.serverApps.agentTools.mcpGateway.port = lib.mkOption {
    type = lib.types.port;
    default = 4444;
    description = "Loopback TCP port serving the AgentGateway MCP endpoint.";
  };

  systemd.services.agentgateway = {
    description = "AgentGateway MCP gateway";
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      DynamicUser = true;
      RuntimeDirectory = "agentgateway-dropbox";
      RuntimeDirectoryMode = "0700";
      ExecStart = start;
      LoadCredential = [
        "chatgpt-client-env:${server.secretsDir}/chatgpt-shared-tools.env"
        "hermes-client-env:${server.secretsDir}/hermes-agent-tools.env"
        "openclaw-client-env:${server.secretsDir}/openclaw-agent-tools.env"
        "codex-client-api-key:${server.secretsDir}/agentgateway/codex-client-api-key"
        "claude-client-api-key:${server.secretsDir}/agentgateway/claude-client-api-key"
        "github-authorization:${server.secretsDir}/agentgateway/github-authorization"
        "youtrack-authorization:${server.secretsDir}/agentgateway/youtrack-authorization"
        "n8n-authorization:${server.secretsDir}/agentgateway/n8n-authorization"
        "dropbox-rclone:${config.my.backups.secrets.rcloneConfigFile}"
      ];
      Restart = "always";
      RestartSec = "2s";
      UMask = "0077";
    };
  };

  systemd.services.tailscale-funnel-claude-mcp = {
    description = "Expose authenticated Claude MCP connector through Tailscale Funnel";
    after = [
      "tailscaled-autoconnect.service"
      "agentgateway.service"
    ];
    requires = [ "agentgateway.service" ];
    wantedBy = [
      "multi-user.target"
      "tailscaled-autoconnect.service"
    ];
    script = ''
      ${config.services.tailscale.package}/bin/tailscale funnel \
        --bg \
        --yes \
        --https=443 \
        --set-path=/mcp \
        http://127.0.0.1:${toString mcpPort}/mcp
    '';
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = false;
    };
  };

  systemd.services.agentgateway-dropbox-refresh = {
    description = "Refresh Dropbox MCP access token";
    requires = [ "agentgateway.service" ];
    after = [ "agentgateway.service" ];
    serviceConfig = {
      Type = "oneshot";
      DynamicUser = true;
      User = "agentgateway";
      ReadWritePaths = [ "/run/agentgateway-dropbox" ];
      UMask = "0077";
      ExecStart = refreshDropbox;
    };
  };

  systemd.timers.agentgateway-dropbox-refresh = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "*:0/30";
    };
  };

  networking.firewall.interfaces.${server.lan.interface}.allowedTCPPorts = [ mcpPort ];
}
