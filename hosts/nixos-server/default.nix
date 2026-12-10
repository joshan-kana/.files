{
  editScope,
  extendScope,
  lib,
  moduleRegistry,
  ...
}:

lib.recursiveUpdate (import ../../profiles/minimal.nix { inherit lib moduleRegistry; }) {
  imports = [
    ./options.nix
    ./hardware.nix
    (import ../../modules/virtualisation/containers/image-locking.nix {
      lockFile = ./container-images.lock;
    })
  ];

  my = {
    scopes.networking.tailscaleClient.enable = false;
    scopes.virtualisation = {
      containers.enable = true;
      vm.enable = true;
    };
    scopes.cli = {
      systemCommands.vm.enable = false;
      killall.enable = false;
      xdgUtils.enable = false;
      trashCli.enable = false;
      nixTree.enable = false;
    };
  };

  system = editScope moduleRegistry.system {
    privilegeSshAgent = { lib, ... }: {
      systemd.tmpfiles.rules = [
        "f+ /etc/elevation-authorized-key 0444 root root - ${
          lib.concatStringsSep "\\n" [
            "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIjtOri4c/7Nw3CMsv+ADMgepdVBTvtBlrTSJR+w5r7s joshan@nixos-server-sudo"
            "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIH2MhLVRuFAl9pssk8T3uxTr332TGoZMqjSoOLGudXpO Joshan's iPhone"
          ]
        }\\n"
      ];
    };
    boot.loader = { lib, ... }: {
      boot.loader = {
        timeout = lib.mkDefault 1;
      };
    };
  };

  cli = extendScope moduleRegistry.cli {
    serverUtilities = { pkgs, ... }: {
      environment.systemPackages = with pkgs; [
        curl
        jq
        rsync
      ];
    };
  };

  serverApps = editScope moduleRegistry.serverApps {
    servarr.transmission = { config, ... }: {
      systemd.services.transmission.unitConfig.ConditionPathIsMountPoint =
        config.services.transmission.settings.incomplete-dir;
    };

    jellyfin =
      {
        config,
        pkgs,
        ...
      }:
      {
        config = {
          hardware.graphics = {
            enable = true;
            extraPackages = [ pkgs.intel-media-driver ];
          };

          users.users.${config.services.jellyfin.user}.extraGroups = [
            "render"
            "video"
          ];
        };
      };
  };

  backups = editScope moduleRegistry.backups {
    secrets =
      {
        config,
        inherited,
        ...
      }:
      {
        services.restic.backups.secrets.paths = [
          config.my.server.secretsDir
        ]
        ++ inherited.services.restic.backups.secrets.paths
        ++ [
          "/etc/passwd"
          "/etc/group"
          "/etc/shadow"
        ];

        systemd.tmpfiles.rules = inherited.systemd.tmpfiles.rules ++ [
          "d ${config.my.server.secretsDir} 0700 root root - -"
          "Z ${config.my.server.secretsDir} ~0700 root root - -"
        ];
      };
  };
  nix =
    extendScope
      (editScope moduleRegistry.nix {
        builders = { inherited, lib, ... }: {
          # The server is not a remote builder for itself.
          nix.buildMachines = lib.filter (
            builder: builder.hostName != "nixos-server.home"
          ) inherited.nix.buildMachines;
        };
      })
      {
        server = { config, ... }: {
          boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

          users.users.${config.my.users.primary.name} = {
            openssh.authorizedKeys.keys = [
              "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEER0NqlNCN0MYwBhWKNnk8iNSApeiDPiXDziS5aU5jz nix-builder"
            ];
            linger = true;
          };
        };
      };
  networking =
    extendScope
      (editScope moduleRegistry.networking {
        ssh = { config, ... }: {
          users.users.${config.my.users.primary.name}.openssh.authorizedKeys.keys = [
            "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGMZdbT05P/naiv07J32DxHDOR5A1z8F9jijeBrDkXWV joshankana@gmail.com"
            "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIG4kCJGHE5VF6YL3Y2almpG/0cl7+h2mMrSRONRXIhZr Shortcuts on Joshan’s iPhone"
            "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIH2MhLVRuFAl9pssk8T3uxTr332TGoZMqjSoOLGudXpO Joshan's iPhone"
          ];
        };
        networkManager =
          { config, lib, ... }:
          let
            inherit (config.my.server) lan;
            lanPrefixLength = builtins.elemAt (lib.splitString "/" lan.subnet) 1;
          in
          {
            networking.networkmanager = {
              settings.main = {
                "ignore-carrier" = "*";
                "no-auto-default" = lan.interface;
              };
              ensureProfiles.profiles."wired-static" = {
                connection = {
                  id = "wired-static";
                  type = "ethernet";
                  "interface-name" = lan.interface;
                  autoconnect = true;
                  "autoconnect-priority" = 100;
                };
                ipv4 = {
                  method = "manual";
                  address1 = "${lan.serverIp}/${lanPrefixLength},${lan.gateway}";
                  "may-fail" = false;
                };
                ipv6.method = "auto";
              };
            };
          };
      })
      {
        server = { pkgs, ... }: {
          # Stable machine identifier required for safe ZFS pool imports.
          networking.hostId = "fa3f98bb";

          # Prevent ARP flux when multiple interfaces participate in the same LAN.
          # Each interface should answer ARP only for addresses assigned to itself.
          boot.kernel.sysctl = {
            "net.ipv4.conf.all.arp_ignore" = 1;
            "net.ipv4.conf.default.arp_ignore" = 1;
            "net.ipv4.conf.all.arp_announce" = 2;
            "net.ipv4.conf.default.arp_announce" = 2;
          };

          environment.systemPackages = with pkgs; [
            iproute2
          ];
        };
        dns =
          {
            config,
            lib,
            ...
          }:

          let
            inherit (config.my) server;
            lanPrefixLength = builtins.elemAt (lib.splitString "/" server.lan.subnet) 1;
            hostDns = "${
              lib.concatStringsSep ";" ([ server.lan.dns.serviceIp ] ++ server.lan.dns.fallbackServers)
            };";

            adguard = rec {
              user = "adguardhome";
              group = server.storage.appData.group.name;
              ip = server.lan.dns.serviceIp;
              port = 53;
              dataDir = "${server.storage.appData.root}/adguard";
              workDir = "${dataDir}/work";
              confDir = "${dataDir}/conf";
              configFile = "${confDir}/AdGuardHome.yaml";
            };

            technitium = {
              user = "technitium";
              group = server.storage.appData.group.name;
              remoteIp = server.lan.serverIp;
              localBackend = "127.0.0.1:5300";
              webPort = 5380;
              stateDir = "${server.storage.appData.root}/technitium";
              adminPasswordFile = "${server.secretsDir}/technitium-admin-password";
            };
          in
          {
            networking.networkmanager.ensureProfiles.profiles."wired-static" = {
              ipv4 = {
                address2 = "${adguard.ip}/${lanPrefixLength}";
                dns = hostDns;
                "ignore-auto-dns" = true;
              };
              ipv6."ignore-auto-dns" = true;
            };

            networking.firewall.allowedTCPPorts = [ adguard.port ];
            networking.firewall.allowedUDPPorts = [ adguard.port ];
            networking.firewall.interfaces.${server.lan.interface} = {
              allowedTCPPorts = [ technitium.webPort ];
              allowedUDPPorts = [ 67 ];
            };

            users.users = {
              ${adguard.user} = {
                isSystemUser = true;
                inherit (adguard) group;
              };
              ${technitium.user} = {
                isSystemUser = true;
                inherit (technitium) group;
              };
            };

            systemd.tmpfiles.rules = [
              "d ${adguard.dataDir} 2750 ${adguard.user} ${adguard.group} - -"
              "d ${adguard.workDir} 2750 ${adguard.user} ${adguard.group} - -"
              "d ${adguard.confDir} 2750 ${adguard.user} ${adguard.group} - -"
              "Z ${adguard.dataDir} - ${adguard.user} ${adguard.group} - -"
              "z ${adguard.configFile} 0660 ${adguard.user} ${adguard.group} - -"
            ];

            services.adguardhome = {
              enable = true;

              # Opens the AdGuard Home web UI port only.
              # DNS port 53 is still opened manually above.
              openFirewall = true;

              # Keep UI-edited settings, but force the critical bind settings from Nix.
              mutableSettings = true;

              # Web UI only on the dedicated LAN DNS service IP.
              extraArgs = [
                "--work-dir ${adguard.workDir}"
                "--config ${adguard.configFile}"
              ];

              settings = {
                http.address = "${adguard.ip}:3000";
                dns = {
                  # DNS only on the dedicated service IP and localhost.
                  bind_hosts = [
                    adguard.ip
                    "127.0.0.1"
                  ];
                  inherit (adguard) port;
                  upstream_dns = [ technitium.localBackend ];
                  # Public fallback resolvers cannot answer private records and may
                  # return cacheable NXDOMAIN during backend outages. Without a
                  # fallback, uncached queries fail until Technitium recovers.
                  fallback_dns = [ ];
                };
              };
            };

            # Technitium owns DNS/DHCP backend state. AdGuard remains the
            # client-facing filtering resolver on the dedicated service IP.
            services.technitium-dns-server = {
              enable = true;
              openFirewall = false;
              roamingDns = {
                enable = true;
                lanSubnet = server.lan.subnet;
                remoteDnsSource = server.lan.serverIp;
                devices = [
                  {
                    name = "mac.home";
                    fallbackHost = "joshans-macbook-pro.tailba46a0.ts.net";
                    port = 22;
                  }
                ];
              };
            };

            systemd.services = {
              adguardhome = {
                after = [
                  "network-online.target"
                  "technitium-dns-server.service"
                ];
                wants = [
                  "network-online.target"
                  "technitium-dns-server.service"
                ];

                serviceConfig = {
                  DynamicUser = lib.mkForce false;
                  User = adguard.user;
                  Group = adguard.group;

                  StateDirectory = lib.mkForce (lib.removePrefix "/var/lib/" adguard.confDir);
                  StateDirectoryMode = "2750";
                  UMask = lib.mkForce "0007";

                  # AdGuard writes runtime databases such as work/data/sessions.db here.
                  ReadWritePaths = [ adguard.workDir ];
                };
              };

              technitium-dns-server = {
                after = [ "network-online.target" ];
                wants = [ "network-online.target" ];

                # Technitium reads these only when creating a fresh dns.config.
                # Runtime DNS/DHCP policy remains application-managed state.
                environment = {
                  DNS_SERVER_DOMAIN = "${config.networking.hostName}.home";
                  DNS_SERVER_ADMIN_PASSWORD_FILE = "/run/credentials/technitium-dns-server.service/admin-password";
                  DNS_SERVER_WEB_SERVICE_LOCAL_ADDRESSES = "${technitium.remoteIp},127.0.0.1";
                };

                serviceConfig = {
                  DynamicUser = lib.mkForce false;
                  User = technitium.user;
                  Group = technitium.group;
                  StateDirectory = lib.mkForce (lib.removePrefix "/var/lib/" technitium.stateDir);
                  StateDirectoryMode = "2750";
                  WorkingDirectory = lib.mkForce technitium.stateDir;
                  UMask = lib.mkForce "0007";
                  LoadCredential = [ "admin-password:${technitium.adminPasswordFile}" ];
                };
              };
            };
          };

        tailscale =
          {
            config,
            lib,
            pkgs,
            ...
          }:

          let
            inherit (config.my) server;
            # Advertise a broader IPv4 route so the directly connected home
            # 192.168.1.0/24 route wins on roaming clients by longest-prefix match.
            homeAdvertisedRoutes = "192.168.0.0/23,fd7a:115c:a1e0:b1a:0:1:c0a8:100/120";

            tailscaleUp = pkgs.writeShellScript "tailscale-up" ''
              set -euo pipefail
              key="$(<${lib.escapeShellArg config.services.tailscale.authKeyFile})"
              if [[ -z "$key" ]]; then
                echo "Tailscale authentication key is empty" >&2
                exit 1
              fi

              printf '%s%s' "$key" ${
                lib.escapeShellArg (
                  lib.pipe config.services.tailscale.authKeyParameters [
                    (lib.filterAttrs (_: value: value != null))
                    (lib.mapAttrsToList (
                      name: value: "${name}=${if builtins.isBool value then lib.boolToString value else value}"
                    ))
                    (lib.concatStringsSep "&")
                    (query: lib.optionalString (query != "") "?${query}")
                  ]
                )
              } |
                ${lib.getExe config.services.tailscale.package} up --auth-key=file:/dev/stdin ${lib.escapeShellArgs config.services.tailscale.extraUpFlags} "$@"
            '';
          in
          {
            networking.firewall.trustedInterfaces = [ config.services.tailscale.interfaceName ];

            systemd.services.tailscaled.path = [ pkgs.iputils ];

            services.tailscale = {
              enable = true;
              openFirewall = true;
              useRoutingFeatures = "server";
              authKeyFile = "${server.secretsDir}/tailscale-oauth-client-secret";
              authKeyParameters = {
                ephemeral = true;
                preauthorized = true;
              };
              extraUpFlags = [
                "--advertise-tags=tag:nixos-server"
                "--hostname=${config.networking.hostName}"
                # Site 1 4via6 mapping keeps the home LAN reachable when a remote
                # network uses the same IPv4 subnet.
                "--advertise-routes=${homeAdvertisedRoutes}"
                "--accept-dns=false"
              ];
              extraSetFlags = [ "--advertise-routes=${homeAdvertisedRoutes}" ];
            };

            # Keep the server's ephemeral Tailscale behaviour, but do not make
            # fresh Tailscale authentication block multi-user boot.
            #
            # The daemon still starts during boot. The auth/connect step still runs
            # automatically, but after multi-user.target so LAN boot is not held up by
            # Tailscale control-plane/auth latency.
            # Like autoconnect below, applying mutable Tailscale settings must not
            # become an ordering dependency of multi-user.target.
            systemd.services.tailscaled-set = {
              before = lib.mkForce [ "shutdown.target" ];
              wantedBy = lib.mkForce [ ];
            };

            systemd.services.tailscaled-autoconnect = {
              after = lib.mkForce [
                "tailscaled.service"
                "multi-user.target"
              ];
              before = lib.mkForce [ "shutdown.target" ];
              wants = [ "tailscaled-set.service" ];
              preStart = ''
                if ${config.services.tailscale.package}/bin/tailscale status --json 2>/dev/null |
                  ${pkgs.jq}/bin/jq -e '.BackendState == "Running"' >/dev/null; then
                  exit 0
                fi

                clientId="$(<${lib.escapeShellArg "${server.secretsDir}/tailscale-oauth-client-id"})"
                clientSecret="$(<${lib.escapeShellArg config.services.tailscale.authKeyFile})"
                if [[ -z "$clientId" || -z "$clientSecret" ]]; then
                  echo "Tailscale OAuth credentials are empty" >&2
                  exit 1
                fi

                token="$(${pkgs.curl}/bin/curl -fsS --max-time 5 \
                  --data-urlencode client_id@<(printf '%s' "$clientId") \
                  --data-urlencode client_secret@<(printf '%s' "$clientSecret") \
                  --data-urlencode "scope=devices:core" \
                  --data-urlencode "tags=tag:nixos-server" \
                  https://api.tailscale.com/api/v2/oauth/token | \
                  ${pkgs.jq}/bin/jq -er '.access_token | strings | select(length > 0)')"

                auth="$(printf '%s:' "$token" | ${pkgs.coreutils}/bin/base64 -w0)"
                authenticatedCurl() {
                  printf 'Authorization: Basic %s\n' "$auth" |
                    ${pkgs.curl}/bin/curl -fsS --max-time 5 --header @- "$@"
                }

                authenticatedCurl \
                  'https://api.tailscale.com/api/v2/tailnet/-/devices?isEphemeral=true&tags=tag%3Anixos-server' | \
                  ${pkgs.jq}/bin/jq -r \
                    '.devices[] | select(.hostname == "${config.networking.hostName}") | .nodeId' | \
                  while read -r id; do
                    authenticatedCurl -X DELETE "https://api.tailscale.com/api/v2/device/$id" >/dev/null
                  done
              '';

              # The upstream autoconnect script expands the key into a process argument.
              # Remove this override when the module uses file-based authentication.
              script = lib.mkForce ''
                getState() {
                  tailscale status --json --peers=false | jq -r '.BackendState'
                }

                lastState=""
                while state="$(getState)"; do
                  if [[ "$state" != "$lastState" ]]; then
                    case "$state" in
                      NeedsLogin|NeedsMachineAuth|Stopped)
                        echo "Server needs authentication, sending auth key"
                        ${tailscaleUp}
                        ;;
                      Running)
                        echo "Tailscale is running"
                        systemd-notify --ready
                        exit 0
                        ;;
                      *)
                        echo "Waiting for Tailscale State = Running or systemd timeout"
                        ;;
                    esac
                    echo "State = $state"
                  fi
                  lastState="$state"
                  sleep .5
                done
              '';
              serviceConfig = {
                Restart = "on-failure";
                RestartSec = "10s";
              };
            };

            # When an ephemeral node is removed remotely, tailscaled can keep
            # reporting Running while map polls fail with 404 indefinitely.
            # Reauthenticate only for this explicit error, not a WAN outage.
            systemd.services.tailscaled-recover = {
              description = "Recover a deleted Tailscale ephemeral node";
              after = [
                "tailscaled.service"
                "multi-user.target"
              ];
              serviceConfig.Type = "oneshot";
              script = ''
                if ! ${config.services.tailscale.package}/bin/tailscale status --json 2>/dev/null |
                  ${pkgs.jq}/bin/jq -e '.BackendState == "Running" and .Self.Online == false' >/dev/null; then
                  exit 0
                fi

                if ! ${pkgs.systemd}/bin/journalctl -u tailscaled.service --since '2 minutes ago' -o cat --no-pager |
                  ${pkgs.gnugrep}/bin/grep -Fq 'initial fetch failed 404: node not found'; then
                  exit 0
                fi

                ${tailscaleUp} --force-reauth --timeout=30s
              '';
            };

            systemd.timers.tailscaled-recover = {
              description = "Check for deleted Tailscale ephemeral nodes";
              wantedBy = [ "timers.target" ];
              timerConfig = {
                OnBootSec = "30s";
                OnUnitActiveSec = "1m";
                AccuracySec = "5s";
              };
            };

            calendarSync =
              { config, ... }:
              let
                inherit (config.my) server;
                webhookPath = "youtrack-calendar-a5c05b8c08849e7c2f7c";
              in
              {
                systemd.services.tailscale-funnel-youtrack-calendar = {
                  description = "Expose the YouTrack calendar sync webhook through Tailscale Funnel";
                  after = [
                    "tailscaled-autoconnect.service"
                    "tailscale-funnel-webhooks.service"
                    "docker-n8n.service"
                  ];
                  wants = [ "docker-n8n.service" ];
                  wantedBy = [ "tailscaled-autoconnect.service" ];
                  script = ''
                    ${config.services.tailscale.package}/bin/tailscale funnel \
                      --bg \
                      --yes \
                      --https=443 \
                      --set-path=/webhook/${webhookPath} \
                      http://${server.lan.serverIp}:5678/webhook/${webhookPath}
                  '';
                  serviceConfig = {
                    Type = "oneshot";
                    RemainAfterExit = false;
                  };
                };
              };
          };
      };
  virtualisation = editScope moduleRegistry.virtualisation {
    containers = _: {
      virtualisation.oci-containers.backend = "docker";
    };

    vm = { lib, ... }: {
      virtualisation.vmVariant = {
        services.restic.backups = lib.mkForce { };
        services.snapper.configs = lib.mkForce { };

        # The VM does not have the dedicated LAN addresses used by the DNS services.
        services.adguardhome.enable = lib.mkForce false;
        services.technitium-dns-server.enable = lib.mkForce false;
      };
    };
  };
  storage =
    {
      config,
      lib,
      pkgs,
      ...
    }:

    let
      inherit (config.my) server;
      inherit (config.my.backups) retention;
      inherit (config.my.users) primary;
      inherit (server) storage;
      snapshotInterval = "*:0/${toString storage.snapshots.intervalMinutes}";
      resticUnlock = ''
        #!${pkgs.runtimeShell}
        ${pkgs.restic}/bin/restic unlock
      '';
    in
    {
      assertions = [
        {
          assertion =
            storage.snapshots.intervalMinutes <= 60 && lib.mod 60 storage.snapshots.intervalMinutes == 0;
          message = "my.server.storage.snapshots.intervalMinutes must divide one hour evenly.";
        }
      ];

      users = {
        groups = {
          ${storage.appData.group.name}.gid = storage.appData.group.id;
          ${storage.dataRoot.group.name}.gid = storage.dataRoot.group.id;
        };

        users.${primary.name}.extraGroups = [
          storage.appData.group.name
          storage.dataRoot.group.name
        ];
      };

      environment.systemPackages = with pkgs; [ acl ];

      boot = {
        supportedFilesystems = [
          "btrfs"
          "zfs"
        ];
        zfs.extraPools = [ storage.dataRoot.poolName ];
        zfs.forceImportRoot = false;
      };

      services.userborn.enable = true;

      config.fileSystems."${storage.dataRoot.path}/media/downloads/incomplete" = {
        device = "${storage.dataRoot.poolName}/downloads-incomplete";
        fsType = "zfs";
      };

      services.zfs = {
        autoScrub = {
          enable = true;
          pools = [ storage.dataRoot.poolName ];
        };
        trim.enable = false;
      };

      services.sanoid = {
        enable = true;
        interval = snapshotInterval;
        templates.vault = {
          frequent_period = storage.snapshots.intervalMinutes;
          frequently = 60 / storage.snapshots.intervalMinutes;
          hourly = 12;
          daily = 7;
          inherit (retention) weekly monthly;
          autosnap = true;
          autoprune = true;
        };
        datasets."${storage.dataRoot.poolName}/data" = {
          useTemplate = [ "vault" ];
          recursive = "zfs";
        };
      };

      # Allow Sanoid's ZFS permission operations to finish under I/O contention.
      systemd.services.sanoid.serviceConfig = {
        TimeoutStartSec = "5min";
        TimeoutStopSec = "5min";
      };

      services.snapper = {
        inherit snapshotInterval;
        configs.apps = {
          SUBVOLUME = storage.appData.root;
          FSTYPE = "btrfs";
          FREE_LIMIT = config.nix.settings.min-free;
          TIMELINE_CREATE = true;
          TIMELINE_CLEANUP = true;
          TIMELINE_LIMIT_HOURLY = retention.hourly;
          TIMELINE_LIMIT_DAILY = retention.daily;
          TIMELINE_LIMIT_WEEKLY = retention.weekly;
          TIMELINE_LIMIT_MONTHLY = retention.monthly;
        };
      };

      services.restic.backups = {
        apps = {
          repository = "rclone:dropbox:Archives/Backups/nixos-server";
          backupPrepareCommand = resticUnlock;
          passwordFile = "${server.secretsDir}/restic-password";
          rcloneConfigFile = config.my.backups.secrets.rcloneConfigFile;
          paths = [ storage.appData.root ];
          exclude = [
            "${storage.appData.root}/.snapshots"
          ];
          pruneOpts = [
            "--keep-hourly ${toString retention.hourly}"
            "--keep-daily ${toString retention.daily}"
            "--keep-weekly ${toString retention.weekly}"
            "--keep-monthly ${toString retention.monthly}"
          ];
          timerConfig = {
            OnCalendar = "*:0/30";
            Persistent = true;
            RandomizedDelaySec = "5m";
          };
          checkOpts = [ "--read-data-subset=1G" ];
        };
      };

      systemd.tmpfiles.rules = [
        # Keep shared app storage writable by the group while protecting entries from other writers.
        "d ${storage.appData.root} 3770 root ${storage.appData.group.name} - -"
        "a+ ${storage.appData.root} - - - - u:${primary.name}:rwx,g:${storage.appData.group.name}:rwx,d:u:${primary.name}:rwx,d:g:${storage.appData.group.name}:rwx"
        "a+ ${storage.dataRoot.path} - - - - u:${primary.name}:rwx,g:${storage.dataRoot.group.name}:rwx,d:u:${primary.name}:rwx,d:g:${storage.dataRoot.group.name}:rwx"
        "v ${storage.appData.root}/.snapshots 0750 root root - -"
        "a ${storage.appData.root}/.snapshots - - - - u::rwx,g::r-x,o::---,d:u::rwx,d:g::r-x,d:o::---"
      ];
    };
  access =
    {
      config,
      ...
    }:

    {
      home = _: {
        programs.ssh = {
          enable = true;
          enableDefaultConfig = false;
          settings."github.com" = {
            IdentityFile = "${config.my.secretsDir}/id_ed25519";
            IdentitiesOnly = true;
          };
        };
      };
    };
}
