{
  configuration,
  pkgs,
  lib,
}:

let
  key = "synthetic-auth-value";
  keyFile = pkgs.writeText "auth-fixture" "${key}\n";
  tailscale = pkgs.writeShellApplication {
    name = "tailscale";
    text = ''
      case "$1" in
        status)
          if [[ -e "$TMPDIR/authenticated" ]]; then
            echo '{"BackendState":"Running"}'
          else
            echo '{"BackendState":"NeedsLogin"}'
          fi
          ;;
        up)
          shift
          for arg in "$@"; do
            if [[ "$arg" == *${key}* ]]; then
              echo 'Credential exposed in CLI arguments' >&2
              exit 1
            fi
          done
          reference=""
          while [[ $# -gt 0 ]]; do
            case "$1" in
              --auth-key) reference="$2"; shift ;;
              --auth-key=*) reference="''${1#*=}" ;;
            esac
            shift
          done
          [[ "$reference" == file:* ]]
          credential="$(cat "''${reference#file:}")"
          [[ "''${credential%%\?*}" == ${key} ]]
          parameters="&''${credential#*\?}&"
          [[ "$parameters" == *'&ephemeral=false&'* && "$parameters" == *'&preauthorized=false&'* ]]
          touch "$TMPDIR/authenticated"
          ;;
        *) exit 1 ;;
      esac
    '';
  };
  fixture = configuration.extendModules {
    modules = [
      {
        services.tailscale = {
          package = lib.mkForce tailscale;
          authKeyFile = lib.mkForce keyFile;
          authKeyParameters = {
            ephemeral = lib.mkForce false;
            preauthorized = lib.mkForce false;
          };
          extraUpFlags = lib.mkForce [ "--hostname=fixture-node" ];
        };
      }
    ];
  };
  autoconnect = pkgs.writeShellScript "autoconnect-fixture" ''
    set -euo pipefail
    ${fixture.config.systemd.services.tailscaled-autoconnect.script}
  '';
  notify = pkgs.writeShellScriptBin "systemd-notify" ''
    [[ "$1" == --ready ]] && touch "$TMPDIR/ready"
  '';
in
pkgs.runCommand "tailscale-auth-tests"
  {
    nativeBuildInputs = [
      tailscale
      notify
      pkgs.jq
    ];
  }
  ''
    timeout 10s ${autoconnect}
    test -f "$TMPDIR/authenticated"
    test -f "$TMPDIR/ready"
    touch "$out"
  ''
