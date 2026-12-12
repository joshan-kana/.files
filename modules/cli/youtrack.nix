{ pkgs }:

{
  ytTui =
    { lib, scopeConfig, ... }:
    {
      scopeOptions = {
        settings = lib.mkOption {
          type = lib.types.submodule {
            options = {
              pageSize = lib.mkOption {
                type = lib.types.nullOr lib.types.ints.positive;
                default = null;
              };
              maxIssues = lib.mkOption {
                type = lib.types.nullOr lib.types.ints.positive;
                default = null;
              };
              columns = lib.mkOption {
                type = lib.types.nullOr (lib.types.listOf lib.types.str);
                default = null;
              };
              sortColumn = lib.mkOption {
                type = lib.types.nullOr lib.types.str;
                default = null;
              };
              sortDirection = lib.mkOption {
                type = lib.types.nullOr (
                  lib.types.enum [
                    "asc"
                    "desc"
                  ]
                );
                default = null;
              };
            };
          };
          default = { };
          description = "Issue list defaults for yt-tui.";
        };
        keybindings = lib.mkOption {
          type = lib.types.submodule {
            options =
              lib.genAttrs
                [
                  "up"
                  "down"
                  "left"
                  "right"
                  "pageUp"
                  "pageDown"
                  "first"
                  "last"
                  "open"
                  "back"
                ]
                (
                  _:
                  lib.mkOption {
                    type = lib.types.nullOr (lib.types.listOf lib.types.str);
                    default = null;
                  }
                );
          };
          default = { };
          description = "Additional navigation bindings for yt-tui.";
        };
      };
      home = _: {
        home.packages = [ pkgs.yt-tui ];
        home.shellAliases.yt = "yt-tui";
        xdg.configFile."yt-tui/preferences.json".source =
          (pkgs.formats.json { }).generate "yt-tui-preferences.json"
            {
              settings = lib.filterAttrs (_: value: value != null) {
                page_size = scopeConfig.settings.pageSize;
                max_issues = scopeConfig.settings.maxIssues;
                fields = scopeConfig.settings.columns;
                sort_column = scopeConfig.settings.sortColumn;
                sort_direction = scopeConfig.settings.sortDirection;
              };
              keys = lib.filterAttrs (_: value: value != null) scopeConfig.keybindings;
            };
      };
    };

  youtrackTui =
    { lib, scopeConfig, ... }:
    {
      scopeOptions = {
        settings = lib.mkOption {
          type = lib.types.submodule {
            options = {
              startScreen = lib.mkOption {
                type = lib.types.nullOr (
                  lib.types.enum [
                    "home"
                    "issues"
                    "articles"
                    "projects"
                    "groups"
                    "users"
                  ]
                );
                default = null;
              };
              pageSize = lib.mkOption {
                type = lib.types.nullOr lib.types.ints.positive;
                default = null;
              };
            };
          };
          default = { };
          description = "Startup and issue list defaults for youtrack-tui.";
        };
        keybindings = lib.mkOption {
          type = lib.types.submodule {
            options =
              lib.genAttrs
                [
                  "up"
                  "down"
                  "left"
                  "right"
                  "pageUp"
                  "pageDown"
                  "first"
                  "last"
                  "open"
                  "activate"
                  "back"
                ]
                (
                  _:
                  lib.mkOption {
                    type = lib.types.nullOr (lib.types.listOf lib.types.str);
                    default = null;
                  }
                );
          };
          default = { };
          description = "Additional navigation bindings for youtrack-tui.";
        };
      };
      home = _: {
        home.packages = [ pkgs.youtrack-tui ];
        home.shellAliases.ytm = "youtrack";
        xdg.configFile."youtrack-tui/preferences.json".source =
          (pkgs.formats.json { }).generate "youtrack-tui-preferences.json"
            {
              settings = lib.filterAttrs (_: value: value != null) {
                startScreen = scopeConfig.settings.startScreen;
                pageSize = scopeConfig.settings.pageSize;
              };
              keys = lib.filterAttrs (_: value: value != null) scopeConfig.keybindings;
            };
      };
    };
}
