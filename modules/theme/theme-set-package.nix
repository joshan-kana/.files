{
  lib,
  pkgs,
  configurationName ? "",
  configuredTheme ? null,
  repoPath,
  expectedUser ? "",
  allowedHosts ? [ ],
}:
let
  registry = import ./registry.nix { inherit lib pkgs; };
  manifest = pkgs.writeText "nix-theme-registry.json" (
    builtins.toJSON {
      inherit (registry) default;
      themes = lib.mapAttrsToList (
        name: value:
        {
          inherit name;
          inherit (value) label;
          polarity = value.polarity or "dark";
        }
        // lib.optionalAttrs (value ? colors) {
          preview =
            let
              inherit (value) colors;
            in
            {
              background = "#${colors.base00}";
              surface = "#${colors.base01}";
              outline = "#${colors.base03}";
              text = "#${colors.base05}";
              swatches = [
                "#${colors.base08}"
                "#${colors.base0A}"
                "#${colors.base0B}"
                "#${colors.base0D}"
                "#${colors.base0E}"
              ];
            };
        }
      ) registry.variants;
    }
  );
in
pkgs.writeShellApplication {
  name = "theme-set";
  runtimeInputs =
    with pkgs;
    [
      coreutils
      flock
      fzf
      gawk
      jq
      nh
    ]
    ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.systemd ];
  text = ''
    configuredTheme=${
      lib.escapeShellArg (if configuredTheme == null then registry.default else configuredTheme)
    }
    configurationName=${lib.escapeShellArg configurationName}
    allowedHosts=(${lib.escapeShellArgs allowedHosts})
    repoPath=${lib.escapeShellArg (toString repoPath)}
    themeFlakeRef="path:$repoPath?dir=modules/theme"
    manifest=${lib.escapeShellArg (toString manifest)}
    expectedUser=${lib.escapeShellArg expectedUser}
    platform=${lib.escapeShellArg (if pkgs.stdenv.hostPlatform.isDarwin then "darwin" else "os")}
    operationDir="''${XDG_STATE_HOME:-$HOME/.local/state}/${
      if pkgs.stdenv.hostPlatform.isDarwin then "theme-set" else "desktop-shell/theme-operation"
    }"
    operationUnit=desktop-shell-theme-apply.service
    operationLabel=theme-set-apply
  ''
  + builtins.readFile ./theme-set.sh;
}
