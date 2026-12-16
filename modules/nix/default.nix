{
  config,
  configurationName,
  inputs,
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

  builders =
    _:
    let
      builders = lib.filterAttrs (
        name: host: name != configurationName && host.config.my.nix.builder != null
      ) (inputs.self.nixosConfigurations // inputs.self.darwinConfigurations);
      remoteProgram = "/run/current-system/sw/bin/nix-daemon --option builders @/dev/null";
      machines = lib.mapAttrsToList (
        _: host:
        host.config.my.nix.builder
        // {
          hostName = "${host.config.my.nix.builder.hostName}?remote-program=${lib.escapeURL remoteProgram}";
          protocol = "ssh-ng";
          sshUser = host.config.my.users.primary.name;
          sshKey = nixBuilderSecret;
        }
      ) builders;
    in
    {
      nix = {
        distributedBuilds = machines != [ ];
        buildMachines = machines;
      };

      config = lib.mkIf (config.my.nix.builder != null) {
        users.users.${config.my.users.primary.name}.openssh.authorizedKeys.keys = [
          ''restrict,command="${remoteProgram} --stdio" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEER0NqlNCN0MYwBhWKNnk8iNSApeiDPiXDziS5aU5jz nix-builder''
        ];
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
