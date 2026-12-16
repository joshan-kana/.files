{
  editScope,
  extendScope,
  lib,
  moduleRegistry,
  ...
}:

lib.recursiveUpdate (import ../../profiles/workstation.nix { inherit moduleRegistry; }) {
  my.users.primary.homeRoot = "/Users";

  nix = editScope moduleRegistry.nix {
    builders =
      {
        config,
        inherited,
        lib,
        system,
        ...
      }:
      {
        my.nix.builder = {
          rank = 2;
          machine = {
            hostName = "${config.networking.hostName}.home";
            publicHostKey = "c3NoLWVkMjU1MTkgQUFBQUMzTnphQzFsWkRJMU5URTVBQUFBSUltSDMwckd3cm82d0V2UTltQkhoZ1k3TExtbTdjam9ibXcrSUJ2NjdRanEK";
            inherit system;
          };
        };

        # Use the local SSH ports for builders hosted by this Mac.
        nix.buildMachines = map (
          builder:
          builder
          // {
            hostName =
              lib.replaceStrings [ "${config.networking.hostName}.home:" ] [ "127.0.0.1:" ]
                builder.hostName;
          }
        ) inherited.nix.buildMachines;
      };
  };

  networking = editScope moduleRegistry.networking {
    ssh = _: {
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
              ForwardAgent = true;
              PermitLocalCommand = true;
              LocalCommand = "/usr/bin/ssh-add --apple-use-keychain ~/.ssh/nixos-server-sudo >/dev/null 2>&1";
            };
            nixos-arm-parallels = {
              HostName = "nixos-arm-parallels.local";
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
  };
}
