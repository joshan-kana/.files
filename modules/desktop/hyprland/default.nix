{
  config,
  lib,
  pkgs,
  ...
}:

let
  xwaylandEnabled = true;
  terminal = config.my.defaults.terminal;
  kwalletPamInit = pkgs.writeShellApplication {
    name = "desktop-shell-kwallet-pam-init";
    runtimeInputs = [
      pkgs.gawk
      pkgs.iproute2
      pkgs.systemd
    ];
    text = ''
      trap 'systemctl --user unset-environment PAM_KWALLET5_LOGIN || true' EXIT
      # Read every socket to avoid SIGPIPE under pipefail; compare the bound path exactly.
      if [ -n "''${PAM_KWALLET5_LOGIN:-}" ] && ss -xlnH | awk -v socket="$PAM_KWALLET5_LOGIN" '$5 == socket { found = 1 } END { exit !found }'; then
        ${pkgs.kdePackages.kwallet-pam}/libexec/pam_kwallet_init
      fi
    '';
  };

  localScratchpad = pkgs.writeShellApplication {
    name = "desktop-shell-local-scratchpad";
    runtimeInputs = [
      config.programs.hyprland.package
      pkgs.jq
      pkgs.libnotify
    ];
    text = builtins.readFile ./shell/scripts/local-scratchpad.sh;
  };
in
{
  programs.hyprland = {
    xwayland.enable = xwaylandEnabled;
    withUWSM = true;
  };
  environment.sessionVariables.WLR_NO_HARDWARE_CURSORS = "1";

  sessionPersistence = _: {
    home = _: {
      home.packages = [ pkgs.hypr-persist ];

      xdg.configFile."hypr/hypr-persist.toml".text = ''
        [general]
        save_interval = 120
        restore_on_start = true
        per_window_launch = true
        restore_geometry = true
        restore_layout = true

        [rules]
        exclude = [
          "^xdg-desktop-portal.*",
          "^org\\.kde\\.polkit.*",
          "^polkit-.*",
          "^hyprland-dialog$",
        ]
      '';

      wayland.windowManager.hyprland.settings.config.dwindle.preserve_split = true;

      systemd.user.services.hypr-persist = {
        Unit = {
          Description = "Save and restore Hyprland sessions";
          ConditionEnvironment = "XDG_CURRENT_DESKTOP=Hyprland";
          After = [ "graphical-session.target" ];
          PartOf = [ "graphical-session.target" ];
        };
        Service = {
          Environment = "PATH=/etc/profiles/per-user/%u/bin:/run/current-system/sw/bin";
          ExecStart = "${pkgs.hypr-persist}/bin/hypr-persist";
          Restart = "on-failure";
          RestartSec = 3;
        };
        Install.WantedBy = [ "graphical-session.target" ];
      };
    };
  };

  crashRecovery = _: {
    # Keep the Wayland socket alive while start-hyprland handles compositor
    # crashes, safe-mode retries, and clean logout.
    systemd.user.services =
      lib.genAttrs
        [
          "wayland-wm@hyprland.desktop"
          "wayland-wm@hyprland-uwsm.desktop"
        ]
        (_: {
          overrideStrategy = "asDropin";
          serviceConfig = {
            Environment = "PATH=/etc/profiles/per-user/%u/bin:/run/current-system/sw/bin";
            ExecStart = [
              ""
              "${lib.getExe pkgs.uwsm} aux exec -- %I ${lib.getExe pkgs.wl-restart} -- ${lib.getExe' config.programs.hyprland.package "start-hyprland"} --path ${lib.getExe' config.programs.hyprland.package "Hyprland"} --"
            ];
          };
        });

    environment.sessionVariables.QT_WAYLAND_RECONNECT = "1";
  };

  systemd.user.services = {
    xdg-desktop-portal-hyprland = {
      overrideStrategy = "asDropin";
      serviceConfig.RestartSec = 3;
    };
    xdg-desktop-portal-gtk = {
      overrideStrategy = "asDropin";
      serviceConfig = {
        Restart = "on-failure";
        RestartSec = 3;
      };
    };
  };

  shell = import ./shell;

  lock = _: {
    security.pam.services.desktop-shell = { };
  };

  cliphist = _: {
    home = _: {
      services.cliphist = { };
    };
  };

  home = _: {
    home.packages = with pkgs; [
      localScratchpad
      wl-clipboard
      brightnessctl
      awww
      networkmanagerapplet
      playerctl
      grimblast
      nwg-displays
      wlr-randr
    ];

    home.shellAliases = {
      h = "uwsm start hyprland.desktop";
    };

    # The PAM socket is single-use. A reactivation cannot reuse its consumed
    # listener, even when login variables are imported into the manager again.
    systemd.user.services.kwallet-pam-init = {
      Unit = {
        Description = "Initialize KWallet from PAM login";
        ConditionEnvironment = "PAM_KWALLET5_LOGIN";
        After = [ "wayland-session-waitenv.service" ];
      };
      Service = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = lib.getExe kwalletPamInit;
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };

    # Home Manager's sourced-once flags belong to individual shells, not the
    # user manager. Their presence suppresses fresh session variables in new
    # shells after a themed system activation.
    xdg.configFile."uwsm/env".text = ''
      export UWSM_NEVER_EXPORT_VARNAMES="__HM_SESS_VARS_SOURCED __HM_ZSH_SESS_VARS_SOURCED"
    '';

    wayland.windowManager.hyprland =
      let
        lua = lib.generators.mkLuaInline;
        mod = keys: lua ''mainMod .. " + ${keys}"'';
        meh = keys: lua ''mehMod .. " + ${keys}"'';
        bind = keys: dispatcher: flags: {
          _args = [
            keys
            (lua dispatcher)
          ]
          ++ lib.optional (flags != { }) flags;
        };
        exec = command: "hl.dsp.exec_cmd(${lib.generators.toLua { } command})";
        keybindings = (import ./keybindings.nix).bindings {
          inherit terminal;
          browser = config.my.defaults.browser;
        };
        globalKeybindings = lib.filter (binding: binding.submap == null) keybindings;
        launcherKeybindings = lib.filter (binding: binding.submap == "launcher") keybindings;
        passthruKeybindings = lib.filter (binding: binding.submap == "passthru") keybindings;
        actionDispatcher =
          action:
          {
            exec = exec action.value;
            global = "hl.dsp.global(${lib.generators.toLua { } action.value})";
            dispatcher = action.value;
          }
          .${action.type};
        renderBinding =
          binding:
          let
            extraMods = lib.filter (name: name != "main" && name != "meh") binding.mods;
            chord = lib.concatStringsSep " + " ((map lib.toUpper extraMods) ++ [ binding.key ]);
            keys =
              if lib.elem "meh" binding.mods then
                meh chord
              else if lib.elem "main" binding.mods then
                mod chord
              else
                chord;
            dispatcher = actionDispatcher binding.action;
          in
          bind keys dispatcher binding.flags;
      in
      {
        xwayland.enable = xwaylandEnabled;
        systemd.enable = false;
        configType = "lua";

        settings = {
          mainMod._var = "SUPER";
          mehMod._var = "CTRL + ALT + SHIFT";

          config = {
            xwayland.force_zero_scaling = true;

            input = {
              kb_layout = "us";
              kb_variant = "";
              kb_model = "";
              kb_options = "";
              kb_rules = "";
              repeat_rate = 35;
              repeat_delay = 225;
              follow_mouse = 1;
              accel_profile = "flat";
              sensitivity = 0.5;

              touchpad = {
                natural_scroll = true;
                scroll_factor = 0.2;
                tap_to_click = true;
                tap_and_drag = true;
              };
            };

            general = {
              gaps_in = 5;
              gaps_out = 15;
              border_size = 0;
              layout = "dwindle";
              allow_tearing = false;
            };

            decoration = {
              rounding = 10;
              # Modal layer dimming should be subtle, not the compositor's
              # heavy 0.4 default. Authentication has its own themed scrim.
              dim_around = 0.12;
              dim_special = 0.12;

              blur = {
                enabled = true;
                size = 15;
                passes = 3;
                special = true;
                new_optimizations = true;
              };

              shadow = {
                enabled = true;
                range = 18;
                render_power = 2;
              };
            };

            animations.enabled = true;
            dwindle.preserve_split = true;
            master.new_status = "slave";

            misc = {
              force_default_wallpaper = 0;
              disable_hyprland_logo = true;
              disable_splash_rendering = true;
              enable_swallow = true;
              swallow_regex = "^(${lib.escapeRegex terminal})$";
              focus_on_activate = true;
            };
          };

          curve = {
            _args = [
              "myBezier"
              {
                type = "bezier";
                points = [
                  [
                    0.05
                    0.9
                  ]
                  [
                    0.1
                    1.05
                  ]
                ];
              }
            ];
          };

          animation = [
            {
              leaf = "windows";
              enabled = true;
              speed = 4;
              bezier = "myBezier";
            }
            {
              leaf = "windowsOut";
              enabled = true;
              speed = 4;
              bezier = "default";
              style = "popin 80%";
            }
            {
              leaf = "border";
              enabled = true;
              speed = 4;
              bezier = "default";
            }
            {
              leaf = "borderangle";
              enabled = true;
              speed = 4;
              bezier = "default";
            }
            {
              leaf = "fade";
              enabled = true;
              speed = 4;
              bezier = "default";
            }
            {
              leaf = "workspaces";
              enabled = true;
              speed = 4;
              bezier = "default";
            }
            {
              leaf = "specialWorkspace";
              enabled = true;
              speed = 4;
              bezier = "default";
              style = "slidefadevert 20%";
            }
          ];

          gesture = {
            fingers = 3;
            direction = "horizontal";
            action = "workspace";
          };

          device = {
            name = "epic-mouse-v1";
            sensitivity = -0.5;
          };

          # This 1×1 Top-layer surface appears only for global modal
          # widgets. The persistent Overlay-level modal host stays undimmed.
          layer_rule = [
            {
              match.namespace = "^desktop-shell-modal-dim$";
              dim_around = true;
            }
          ];

          window_rule = [
            {
              # The theme prompt must coexist with the centre picker and the
              # desktop, even on the system-owned special workspace.
              match.class = "DesktopShellThemeSwitch";
              float = true;
              size = [
                640
                390
              ];
              move = [
                64
                90
              ];
            }
          ];

          on = {
            _args = [
              "hyprland.start"
              (lua ''
                function()
                  hl.exec_cmd("systemd-run --user --quiet --collect --property=PartOf=wayland-session@hyprland.desktop.target -- nm-applet --indicator")
                end
              '')
            ];
          };

          bind = map renderBinding globalKeybindings;
        };

        submaps = {
          launcher.settings.bind = map renderBinding launcherKeybindings;
          passthru.settings.bind = map renderBinding passthruKeybindings;
        };

        # nwg-displays writes ~/.config/hypr/monitors.lua for Hyprland 0.55+.
        extraConfig = ''
          local configHome = os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")
          local monitorsFile = io.open(configHome .. "/hypr/monitors.lua", "r")
          if monitorsFile then
            monitorsFile:close()
            require("monitors")
          end
          local layoutsFile = configHome .. "/hypr/workspace-layouts.lua"
          local layouts = io.open(layoutsFile, "r")
          if layouts then
            layouts:close()
            dofile(layoutsFile)
          end

          local inputFile = configHome .. "/hypr/desktop-input.lua"
          local inputOverrides = io.open(inputFile, "r")
          if inputOverrides then
            inputOverrides:close()
            dofile(inputFile)
          end

          local appRulesFile = configHome .. "/hypr/desktop-window-rules.lua"
          local appRules = io.open(appRulesFile, "r")
          if appRules then
            appRules:close()
            dofile(appRulesFile)
          end

          -- Size the tiled special workspaces relative to their actual output.
          local function setSpecialWorkspaceGaps(name, monitor)
            if not monitor or not name or (name ~= "special:magic" and not name:match("^special:local%-%d+$")) then
              return
            end
            local width = monitor.width / monitor.scale
            local height = monitor.height / monitor.scale
            local horizontal = math.min(430, math.floor(width / 4))
            local vertical = math.min(180, math.floor(height / 5))
            hl.workspace_rule({
              workspace = name,
              gaps_in = 12,
              gaps_out = { top = vertical, right = horizontal, bottom = vertical, left = horizontal },
            })
          end

          local function refreshSpecialWorkspaceGaps()
            local active = hl.get_active_monitor()
            if active then
              setSpecialWorkspaceGaps("special:magic", active)
              for number = 1, 10 do
                setSpecialWorkspaceGaps("special:local-" .. number, active)
              end
            end
            -- Active workspaces on other outputs must use their own dimensions.
            for _, monitor in ipairs(hl.get_monitors()) do
              if monitor.active_special_workspace then
                setSpecialWorkspaceGaps(monitor.active_special_workspace.name, monitor)
              end
            end
          end

          hl.on("monitor.layout_changed", refreshSpecialWorkspaceGaps)
          hl.on("workspace.special_active", function(workspace, monitor)
            if workspace then
              setSpecialWorkspaceGaps(workspace.name, monitor)
            end
          end)
          refreshSpecialWorkspaceGaps()
        '';
      };
  };
}
