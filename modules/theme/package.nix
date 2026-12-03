{
  lib,
  pkgs,
  configurationName ? "",
  configuredTheme ? "",
  repoPath,
  expectedUser ? "",
  allowedHosts ? [ ],
}:
let
  registry = import ./registry.nix { inherit lib pkgs; };
  platformConfig =
    lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
      nhCommand = "os";
      runtimeInputs = [ pkgs.systemd ];
    }
    // lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
      nhCommand = "darwin";
    };
  manifest = pkgs.writeText "nix-theme-registry.json" (
    builtins.toJSON {
      inherit (registry) default;
      themes = lib.mapAttrsToList (
        name: value:
        {
          inherit name;
          inherit (value) label;
          inherit (registry.resolve name) polarity;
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
    ++ (platformConfig.runtimeInputs or [ ]);
  text = ''
    configuredTheme=${lib.escapeShellArg configuredTheme}
    configurationName=${lib.escapeShellArg configurationName}
    allowedHosts=(${lib.escapeShellArgs allowedHosts})
    repoPath=${lib.escapeShellArg (toString repoPath)}
    themeFlakeRef="path:$repoPath?dir=modules/theme"
    manifest=${lib.escapeShellArg (toString manifest)}
    expectedUser=${lib.escapeShellArg expectedUser}
    nhCommand=${
      lib.escapeShellArg (
        platformConfig.nhCommand
          or (throw "theme-set: unsupported platform ${pkgs.stdenv.hostPlatform.system}")
      )
    }
    operationDir="''${XDG_STATE_HOME:-$HOME/.local/state}/theme-set"
    operationLabel=theme-set-apply
    operationUnit="$operationLabel.service"
  ''
  + builtins.readFile ./theme-set.sh;
}
