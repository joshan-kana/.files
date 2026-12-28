{
  config,
  inputs,
  lib,
  pkgs,
  system,
  ...
}:

let
  inherit (lib.systems.elaborate system) isLinux;
  cacheUrl = config.my.networking.cacheUrl;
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
    netrc-file = "${config.my.secretsDir}/niks3-netrc";
    substituters = [
      "https://cache.nixos.org/"
      "https://install.determinate.systems"
      "https://nix-community.cachix.org"
      "https://cache.numtide.com"
      "https://nixos-raspberrypi.cachix.org"
      cacheUrl
    ];
    trusted-public-keys = [
      "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
      "cache.flakehub.com-3:hJuILl5sVK4iKm86JzgdXW12Y2Hwd5G07qKtHTOcDCM="
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
      "nixos-raspberrypi.cachix.org-1:4iMO9LXa8BqhU+Rpg6LQKiGa2lsNh/j2oiYLNOQ5sPI="
      config.my.networking.cachePublicKey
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

  services.niks3-auto-upload = {
    enable = true;
    serverUrl = cacheUrl;
    authTokenFile = "${config.my.secretsDir}/niks3-api-token";
  };

  builders = _: {
    nix.distributedBuilds = true;

    mac = _: {
      nix.buildMachines = [
        {
          hostName = "mac.home";
          protocol = "ssh-ng";
          sshUser = inputs.self.darwinConfigurations.mac.config.my.users.primary.name;
          sshKey = nixBuilderSecret;
          publicHostKey = "c3NoLWVkMjU1MTkgQUFBQUMzTnphQzFsWkRJMU5URTVBQUFBSUltSDMwckd3cm82d0V2UTltQkhoZ1k3TExtbTdjam9ibXcrSUJ2NjdRanEK";
          system = "aarch64-darwin";
          maxJobs = 12;
        }
      ];
    };

    orbstack = _: {
      nix.buildMachines = [
        {
          hostName = "mac.home:32223";
          protocol = "ssh-ng";
          sshUser = inputs.self.nixosConfigurations.nixos-orbstack.config.my.users.primary.name;
          sshKey = nixBuilderSecret;
          publicHostKey = "c3NoLWVkMjU1MTkgQUFBQUMzTnphQzFsWkRJMU5URTVBQUFBSUM3bFdSS3h5cXFJWXhSckJ6cU83eU9vcVBKTWQ5R2ZQSU9oUnpMMEpGVUcK";
          system = "aarch64-linux";
          maxJobs = 12;
          speedFactor = 2;
        }
      ];
    };

    server = _: {
      nix.buildMachines = [
        {
          hostName = "nixos-server.home";
          protocol = "ssh-ng";
          sshUser = inputs.self.nixosConfigurations.nixos-server.config.my.users.primary.name;
          sshKey = nixBuilderSecret;
          publicHostKey = "c3NoLWVkMjU1MTkgQUFBQUMzTnphQzFsWkRJMU5URTVBQUFBSURZUjZOYjNuRDdqcFN0QlJEb1h2MFpEaUFwR1RxK1VUb3oxYTc4QVFMVFA=";
          systems = [
            "x86_64-linux"
            "aarch64-linux"
          ];
          maxJobs = 12;
        }
      ];
    };
  };
}
// lib.optionalAttrs isLinux {
  environment.systemPackages = [ pkgs.determinate-nix-manpages ];
  programs.nix-ld.enable = true;
  programs.nix-ld.libraries = with pkgs; [
    libx11
    libxi
    libxkbcommon
  ];
}
