{
  config,
  lib,
  pkgs,
  system,
  ...
}:

let
  inherit (lib.systems.elaborate system) isDarwin isLinux;
  upstream = builtins.getFlake "github:nlewo/comin/fdc631cb98a9416440f9571205e1a3ce70178c4b";
  version = "0.15.0";
  cominConfig = import "${upstream.outPath}/nix/comin-config.nix" { inherit config pkgs lib; };
in
{
  imports =
    lib.optionals isLinux [ upstream.nixosModules.comin ]
    ++ lib.optionals isDarwin [ upstream.darwinModules.comin ];

  options.services.comin.allowForcePush = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = ''
      Whether Comin may accept non-fast-forward updates to its main branch.
    '';
  };

  config = {
    nixpkgs.overlays = [
      (final: _prev: {
        comin = upstream.packages.${final.stdenv.hostPlatform.system}.comin.overrideAttrs (old: {
          version = "${version}-patched";
          __intentionallyOverridingVersion = true;
          ldflags = [ "-X github.com/nlewo/comin/cmd.version=${version}-patched" ];

          patches = (old.patches or [ ]) ++ [
            ../../patches/comin/allow-force-push.patch
            ../../patches/comin/execution-lifecycle.patch
            ../../patches/comin/manual-retry.patch
            ../../patches/comin/deployment-restart.patch
            ../../patches/comin/stream-reconnect.patch
            ../../patches/comin/watch-tui.patch
          ];
          passthru = (old.passthru or { }) // {
            autoUpdate = false;
          };
        });
      })
    ];
  }
  // lib.optionalAttrs isLinux {
    systemd.services.comin = lib.mkIf config.services.comin.allowForcePush {
      environment.COMIN_ALLOW_FORCE_PUSH = "true";
    };
  }
  // lib.optionalAttrs isDarwin {
    # Keep the launchd job definition stable across switches. Changing its
    # plist during activation unloads the very Comin process running it.
    # The daemon exits after a successful switch and launchd starts the new
    # binary using the updated profile and config symlink.
    environment.etc."comin/config.yaml".source = cominConfig.cominConfigYaml;

    launchd.daemons.comin = lib.mkIf config.services.comin.allowForcePush {
      serviceConfig.EnvironmentVariables.COMIN_ALLOW_FORCE_PUSH = "true";
    };
  };
}
