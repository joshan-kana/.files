{
  config,
  editScope,
  extendScope,
  inputs,
  lib,
  moduleRegistry,
  pkgs,
  ...
}:

lib.recursiveUpdate (import ../../profiles/workstation.nix { inherit lib moduleRegistry; }) {
  imports = [ (import ../../profiles/agent-access.nix { elevation = true; }) ];
  my.users.primary.homeRoot = "/Users";
  my.scopes.nix.builders.mac.enable = false;

  users.knownUsers = [ "herdr-worker" ];
  users.users.herdr-worker = {
    uid = 620;
    gid = 20;
    home = "/Users/herdr-worker";
    createHome = true;
    isHidden = true;
    shell = "/bin/zsh";
  };

  nix = editScope moduleRegistry.nix {
    builders = {
      orbstack = { inherited, ... }: {
        # OrbStack runs on this Mac, so use its local SSH port.
        nix.buildMachines = map (
          builder: builder // { hostName = "127.0.0.1:32223"; }
        ) inherited.nix.buildMachines;
      };
    };
  };

  networking = editScope moduleRegistry.networking {
    ssh = { config, ... }: {
      users.users.${config.my.users.primary.name}.openssh.authorizedKeys.keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMH4QV+csFGZ4ccwm01LuS0OFD/7sG3u4jBGhmEHCxGj gateway"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGMZdbT05P/naiv07J32DxHDOR5A1z8F9jijeBrDkXWV joshankana@gmail.com"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIqf7hcoFxTJEuZCTFycusxHqXRYvlm/j1A2+P2WNOKg openclaw-to-joshan@Joshans-MacBook-Pro.local"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHgLTjmo6ZPfUNMxnT2/Yp0ZHJTon28vCVDmbxjMRNuS chatgpt-shell@nixos-server"
        "restrict,command=\"/run/current-system/sw/bin/nix-daemon --option builders @/dev/null --stdio\" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEER0NqlNCN0MYwBhWKNnk8iNSApeiDPiXDziS5aU5jz nix-builder"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIG8zj5nCZ+5bBGYao1fSq9jKVYElfzlCr8klXeS0eMU4 iphone-a-shell"
      ];
      home = _: {
        programs.ssh = {
          enableDefaultConfig = false;
          includes = [ "~/.orbstack/ssh/config" ];
          settings = {
            nixos-pi = {
              HostName = "nixos-pi.home";
              ForwardAgent = true;
              PermitLocalCommand = true;
              LocalCommand = "/usr/bin/ssh-add --apple-use-keychain ~/.ssh/nixos-pi-sudo >/dev/null 2>&1";
            };
            nixos-server = {
              HostName = "nixos-server.home";
              User = inputs.self.nixosConfigurations.nixos-server.config.my.users.primary.name;
              ForwardAgent = true;
              PermitLocalCommand = true;
              LocalCommand = "/usr/bin/ssh-add --apple-use-keychain ~/.ssh/nixos-server-sudo >/dev/null 2>&1";
            };
            nixos-arm-parallels = {
              HostName = "nixos-arm-parallels.local";
              User = inputs.self.nixosConfigurations.nixos-arm-parallels.config.my.users.primary.name;
              ForwardAgent = true;
              PermitLocalCommand = true;
              LocalCommand = "/usr/bin/ssh-add --apple-use-keychain ~/.ssh/nixos-arm-parallels-sudo >/dev/null 2>&1";
            };
            "github.com" = {
              HostName = "ssh.github.com";
              Port = 443;
              User = "git";
              IdentityFile = "~/.ssh/id_ed25519";
              IdentitiesOnly = true;
            };
            "*" = {
              AddKeysToAgent = "yes";
              StrictHostKeyChecking = "no";
              UseKeychain = true;
            };
          };
        };
      };
    };
  };

  system =
    extendScope
      (editScope moduleRegistry.system {
        privilege = _: {
          security.pam.services.sudo_local.touchIdAuth = true;
          security.sudo.extraConfig = ''
            ${config.my.users.primary.name} ALL=(herdr-worker) NOPASSWD: /usr/bin/env
          '';
        };
        privilegeWorker = _: {
          users.users.automation.uid = 503;
        };
        autoDeploy = _: {
          # OrbStack occupies port 4243 on this Mac.
          services.comin.exporter = {
            listen_address = "127.0.0.1";
            port = 4244;
          };
        };
      })
      {
        herdrWorker = _: {
          environment.systemPackages = [ pkgs.herdr-core ];
          launchd.daemons.herdr-worker-core.serviceConfig = {
            ProgramArguments = [
              "${pkgs.herdr-core}/bin/herdr-core"
              "serve"
            ];
            UserName = "herdr-worker";
            GroupName = "staff";
            WorkingDirectory = "/Users/herdr-worker";
            EnvironmentVariables = {
              HOME = "/Users/herdr-worker";
              HC_SESSION = "chatgpt-shell";
            };
            RunAtLoad = true;
            KeepAlive = true;
          };
        };

        homebrew = _: {
          homebrew = {
            enable = true;
            onActivation.cleanup = "none";
          };
        };
      };

  cli = extendScope moduleRegistry.cli {
    macShell = _: {
      home = { lib, ... }: {
        home = {
          sessionPath = [ "$HOME/.local/bin" ];
          shellAliases = {
            caf = "caffeinate -dims";
            sn = "ssh nixos-server";
            sp = "ssh nixos-arm-parallels";
          };
        };
        programs.zsh.profileExtra = lib.mkBefore ''
          if [[ -x /opt/homebrew/bin/brew ]]; then
            eval "$(/opt/homebrew/bin/brew shellenv)"
            # Prefer declaratively managed tools while Homebrew remains in use.
            typeset -U path
            path=(
              "$HOME/.local/bin"
              "/etc/profiles/per-user/$USER/bin"
              "/run/current-system/sw/bin"
              "$HOME/.nix-profile/bin"
              "''${path[@]}"
            )
          fi
        '';
        programs.zsh.initContent = lib.mkAfter ''
          zd() {
            zip -qry /tmp/upload.zip . && osascript -e 'set the clipboard to POSIX file "/tmp/upload.zip"'
          }
        '';
      };
    };
  };

  desktopApps = extendScope moduleRegistry.desktopApps {
    herdrApp = _: {
      homebrew.casks = [ "herdr-app" ];
    };

    notion = { pkgs, ... }: {
      home = _: {
        home.packages = [ pkgs.notion-app ];
      };
    };

    steam = { pkgs, ... }: {
      home = _: {
        home.packages = [ pkgs.steam ];
      };
    };

    qmkToolbox = { pkgs, ... }: {
      home = _: {
        home.packages = [ pkgs.qmk-toolbox ];
      };
    };

    softubeCentral = _: {
      homebrew.casks = [ "softube-central" ];
    };

    cardinal = _: {
      homebrew.casks = [ "cardinal" ];
    };

    reaper = { pkgs, ... }: {
      home = _: {
        home.packages = [ pkgs.reaper ];
      };
    };

    arduinoIde = { pkgs, ... }: {
      home = _: {
        home.packages = [ pkgs.arduino-ide ];
      };
    };

    kicad = { pkgs, ... }: {
      home = _: {
        home.packages = [ pkgs.kicad ];
      };
    };

    dolphinEmulator = { pkgs, ... }: {
      home = _: {
        home.packages = [ pkgs.dolphin-emu ];
      };
    };

    heroic = { pkgs, ... }: {
      home = _: {
        home.packages = [ pkgs.heroic ];
      };
    };

    ilokLicenseManager = _: {
      homebrew.casks = [ "ilok-license-manager" ];
    };

    izotopeProductPortal = _: {
      homebrew.casks = [ "izotope-product-portal" ];
    };

    nativeAccess = _: {
      homebrew.casks = [ "native-access" ];
    };

    parsec = _: {
      homebrew.casks = [ "parsec" ];
    };

    blender = { pkgs, ... }: {
      home = _: {
        home.packages = [ pkgs.blender ];
      };
    };
  };
}
