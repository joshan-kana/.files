{
  config,
  configurationName,
  pkgs,
  lib,
  system,
  ...
}:

let
  atticCache = "nix-cache";
  atticEndpoint = "http://nixos-server.home:8080";
  inherit (lib.systems.elaborate system) isDarwin isLinux;
  settings = {
    trusted-users = [
      "root"
      config.my.users.primary.name
    ];
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    warn-dirty = false;
    substituters = [
      "https://cache.nixos.org/"
      "https://install.determinate.systems"
      "https://nix-community.cachix.org"
      "https://cache.numtide.com"
      "${atticEndpoint}/${atticCache}"
    ];
    trusted-public-keys = [
      "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
      "cache.flakehub.com-3:hJuILl5sVK4iKm86JzgdXW12Y2Hwd5G07qKtHTOcDCM="
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
      "${atticCache}:y4my04iv4TfFW7Rva6KwYBlMaVH9wnLVYTTkB05Va/o="
    ];
    require-sigs = true;
    fallback = true;
    builders-use-substitutes = true;
  };

  nixBuilderSecret = "${config.my.server.secretsDir or config.my.secretsDir}/nix-builder";
in
{
  nixpkgs.config.allowUnfree = true;
  nix = {
    package = pkgs.determinate-nix-cli;
    inherit settings;
  };

  builders = _: {
    nix = {
      distributedBuilds = true;
      buildMachines =
        lib.mapAttrsToList
          (
            _: builder:
            builder
            // {
              # An SSH builder must not delegate work back to its caller.
              hostName = "${builder.hostName}?remote-program=nix-daemon%20--option%20builders%20@/dev/null";
              protocol = "ssh-ng";
              sshUser = config.my.users.primary.name;
              sshKey = nixBuilderSecret;
              maxJobs = 12;
            }
          )
          (
            builtins.removeAttrs {
              mac = {
                hostName = "mac.home";
                publicHostKey = "c3NoLWVkMjU1MTkgQUFBQUMzTnphQzFsWkRJMU5URTVBQUFBSUltSDMwckd3cm82d0V2UTltQkhoZ1k3TExtbTdjam9ibXcrSUJ2NjdRanEK";
                system = "aarch64-darwin";
              };
              nixos-orbstack = {
                hostName = if configurationName == "mac" then "127.0.0.1:32223" else "mac.home:32223";
                publicHostKey = "c3NoLWVkMjU1MTkgQUFBQUMzTnphQzFsWkRJMU5URTVBQUFBSUM3bFdSS3h5cXFJWXhSckJ6cU83eU9vcVBKTWQ5R2ZQSU9oUnpMMEpGVUcK";
                system = "aarch64-linux";
                speedFactor = 2;
              };
              nixos-server = {
                hostName = "nixos-server.home";
                publicHostKey = "c3NoLWVkMjU1MTkgQUFBQUMzTnphQzFsWkRJMU5URTVBQUFBSURZUjZOYjNuRDdqcFN0QlJEb1h2MFpEaUFwR1RxK1VUb3oxYTc4QVFMVFA=";
                systems = [
                  "x86_64-linux"
                  "aarch64-linux"
                ];
              };
            } [ configurationName ]
          );
    };
  };

  home = _: {
    programs.attic-client = {
      enable = true;
      settings = {
        default-server = "attic";
        servers.attic = {
          endpoint = atticEndpoint;
          token-file = "${config.my.secretsDir}/attic-token";
        };
      };
      watchStore = lib.optionals isLinux [ atticCache ];
    };
    launchd = lib.optionalAttrs isDarwin {
      agents.attic-watch-store = {
        enable = true;
        config = {
          Label = "com.joshankana.attic-watch-store";
          ProgramArguments = [
            "${lib.getExe pkgs.attic-client}"
            "watch-store"
            atticCache
          ];
          RunAtLoad = true;
          KeepAlive = true;
          ThrottleInterval = 30;
        };
      };
    };
  };
}
// lib.optionalAttrs isLinux {
  environment.systemPackages = [ pkgs.determinate-nix-manpages ];
  programs.nix-ld.enable = true;
}
