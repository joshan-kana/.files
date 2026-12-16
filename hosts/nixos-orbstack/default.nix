{
  editScope,
  lib,
  moduleRegistry,
  modulesPath,
  ...
}:

lib.recursiveUpdate (import ../../profiles/minimal.nix { inherit lib moduleRegistry; }) {
  imports = [
    ./generated.nix
    "${modulesPath}/virtualisation/lxc-container.nix"
  ];

  my = {
    paths.repoPath = "/Users/joshan/.files";
    services.ollama.url = "http://host.orb.internal:11434/v1";
    scopes = {
      system.boot.loader.enable = false;
      networking = {
        mdns.enable = false;
        tailscaleClient.enable = false;
      };
      virtualisation = {
        vm.enable = true;
      };
      cli.codex.enable = false;
    };
  };

  system = editScope moduleRegistry.system {
    privilegeSshAgent = _: {
      systemd.tmpfiles.rules = [
        "f+ /etc/elevation-authorized-key 0444 root root - ssh-ed25519\\x20AAAAC3NzaC1lZDI1NTE5AAAAIIjtOri4c/7Nw3CMsv+ADMgepdVBTvtBlrTSJR+w5r7s\\x20joshan@nixos-server-sudo\\n"
      ];
    };
  };

  networking = editScope moduleRegistry.networking {
    ssh = { lib, ... }: {
      services.openssh = {
        enable = lib.mkForce true;
        ports = [ 32223 ];
      };
    };
  };

  nix = editScope moduleRegistry.nix {
    builders =
      {
        config,
        lib,
        system,
        ...
      }:
      {
        my.nix.builder = {
          rank = 0;
          machine = {
            hostName = "mac.home:${toString (lib.head config.services.openssh.ports)}";
            publicHostKey = "c3NoLWVkMjU1MTkgQUFBQUMzTnphQzFsWkRJMU5URTVBQUFBSUM3bFdSS3h5cXFJWXhSckJ6cU83eU9vcVBKTWQ5R2ZQSU9oUnpMMEpGVUcK";
            inherit system;
            speedFactor = 2;
          };
        };
      };
  };

  container = { config, ... }: {
    # OrbStack LXC containers have no Wi-Fi and /etc may be read-only.
    systemd.services.wpa_supplicant.enable = lib.mkIf (config.boot.isContainer or false) (
      lib.mkForce false
    );
    networking.wireless.enable = lib.mkIf (config.boot.isContainer or false) (lib.mkForce false);

    # Ensure the useful wired profile wins over OrbStack/NetworkManager's
    # auto-generated eth0 profile.
    networking.networkmanager.ensureProfiles = lib.mkIf (config.boot.isContainer or false) {
      profiles."Wired connection 1" = {
        connection = {
          id = "Wired connection 1";
          type = "ethernet";
          interface-name = "eth0";
          autoconnect = true;
          autoconnect-priority = 100;
        };
        ipv4.method = "auto";
        ipv6.method = "auto";
      };

      profiles.eth0 = {
        connection = {
          id = "eth0";
          type = "ethernet";
          interface-name = "eth0";
          autoconnect = false;
        };
        ipv4.method = "disabled";
        ipv6.method = "disabled";
      };
    };
  };

  hostEnvironment = _: {
    environment.sessionVariables.SSH_AUTH_SOCK = "/opt/orbstack-guest/run/host-ssh-agent.sock";

    programs.ssh.extraConfig = ''
      Host *
        ForwardAgent yes
    '';
  };
}
