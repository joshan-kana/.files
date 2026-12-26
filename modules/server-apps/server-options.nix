{ config, lib, ... }:

let
  inherit (lib) mkOption types;
in
{
  secretsDir = mkOption {
    type = types.str;
    default = "/root/secrets";
    description = "Root directory for server secret files.";
  };

  niks3 = {
    r2AccountId = mkOption {
      type = types.str;
      default = "1a9a51885e027af9f8aaba9a2c423f79";
      description = "Cloudflare account ID whose R2 API endpoint hosts the Nix cache bucket.";
      example = "0123456789abcdef0123456789abcdef";
    };

    r2Bucket = mkOption {
      type = types.str;
      default = "nix-cache";
      description = "Private Cloudflare R2 bucket used by niks3.";
    };
  };

  storage = {
    appData = {
      root = mkOption {
        type = types.str;
        default = "/var/lib/apps";
        description = "Root directory for server application data.";
      };

      group = {
        name = mkOption {
          type = types.str;
          default = "appdata-editors";
          description = "Group allowed to edit server application data.";
        };

        id = mkOption {
          type = types.ints.positive;
          default = 1500;
          description = "Fixed numeric ID for the application data editor group.";
        };
      };
    };

    dataRoot = {
      path = mkOption {
        type = types.str;
        default = "/srv/vault";
        description = "Mountpoint for bulk server data.";
      };

      poolName = mkOption {
        type = types.str;
        default = "vault";
        description = "Name of the ZFS pool used for bulk server storage.";
      };

      group = {
        name = mkOption {
          type = types.str;
          default = "server-data";
          description = "Group allowed to collaborate on bulk server data.";
        };

        id = mkOption {
          type = types.ints.positive;
          default = 990;
          description = "Fixed numeric ID for the bulk server data group.";
        };
      };
    };

    snapshots.intervalMinutes = mkOption {
      type = types.ints.positive;
      default = 15;
      description = "Minutes between local filesystem snapshots.";
    };
  };

  lan = {
    interface = mkOption {
      type = types.str;
      default = "enp0s20f0u4";
      description = "Primary wired LAN interface for the server.";
    };

    subnet = mkOption {
      type = types.str;
      default = "192.168.1.0/24";
      description = "Primary home LAN subnet.";
    };

    gateway = mkOption {
      type = types.str;
      default = "192.168.1.1";
      description = "Default IPv4 gateway for the home LAN.";
    };

    serverIp = mkOption {
      type = types.str;
      default = "192.168.1.3";
      description = "Primary LAN IPv4 address for the NixOS server.";
    };

    dns = {
      serviceIp = mkOption {
        type = types.str;
        default = "192.168.1.2";
        description = "Dedicated LAN IPv4 address for the local DNS service.";
      };

      fallbackServers = mkOption {
        type = types.listOf types.str;
        default = [
          config.my.server.lan.gateway
          "1.1.1.1"
        ];
        description = "Fallback DNS servers for the NixOS host when the local DNS service is unavailable.";
      };
    };
  };
}
