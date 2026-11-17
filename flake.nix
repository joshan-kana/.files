{
  description = "My first flake!";

  inputs = {
    # Nixpkgs: package collections and system modules.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # Declarative Sonarr, Radarr, and Prowlarr application configuration.
    # Use the upstream flake and its own dependency lock.
    configarr.url = "github:raydak-labs/configarr";

    vela = {
      url = "github:joshan-kana/vela";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Generated schemas kept outside the tracked configuration tree.
    schema-artifacts = {
      url = "github:joshan-kana/.files/schema-artifacts";
      flake = false;
    };

    # TRaSH custom-format definitions, pinned by flake.lock.
    trash-guides = {
      url = "github:TRaSH-Guides/Guides";
      flake = false;
    };

    # Hermes Agent: packaged agent and service integration.
    hermes-agent = {
      url = "github:NousResearch/hermes-agent";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Prebuilt AI agent packages.
    llm-agents.url = "github:numtide/llm-agents.nix";

    # OpenClaw: packaged service integration.
    nix-openclaw.url = "github:openclaw/nix-openclaw";

    # Stylix: declarative themes and typography.
    stylix = {
      url = "github:nix-community/stylix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # nix-darwin: declarative macOS system configuration.
    nix-darwin = {
      url = "github:nix-darwin/nix-darwin";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Home Manager: declarative user configuration.
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Spicetify-nix: a nix flake for the spicetify-cli (theming Spotify)
    spicetify-nix = {
      url = "github:Gerg-L/spicetify-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Plasma-manager: a nix flake for managing KDE Plasma
    plasma-manager = {
      url = "github:nix-community/plasma-manager";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    # Zen Browser: community flake that wraps upstream browser binaries.
    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    pre-commit-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Determinate Nix CLI and manual pages.
    determinate-nix.url = "github:joshan-kana/nix-src";

    # S3-backed Nix binary cache with direct presigned downloads and uploads.
    niks3 = {
      url = "github:Mic92/niks3";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      nix-darwin,
      home-manager,
      stylix,
      treefmt-nix,
      pre-commit-hooks,
      ...
    }@inputs:
    let
      inherit (nixpkgs) lib;

      semantic = import ./lib/semantic-scopes.nix { inherit lib; };
      semanticScopeOptions = import ./modules/options/semantic-scopes.nix { inherit lib; };
      moduleRegistry = import ./modules;

      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];

      forAllSystems = f: lib.genAttrs systems f;

      overlaysFor =
        system:
        (lib.evalModules {
          specialArgs = { inherit inputs system; };
          modules = [
            ./overlays
            ({ lib, ... }: {
              # Host-only options are checked by mkHost, not this package-only evaluation.
              config._module.check = false;
              options.nixpkgs.overlays = lib.mkOption {
                type = lib.types.listOf lib.types.unspecified;
                default = [ ];
              };
            })
          ];
        }).config.nixpkgs.overlays;

      pkgsFor =
        {
          system,
          buildSystem ? system,
          config ? { },
        }:
        import nixpkgs {
          inherit config;
          localSystem.system = buildSystem;
          crossSystem.system = system;
          overlays = lib.optionals (buildSystem == system) (overlaysFor system);
          crossOverlays = lib.optionals (buildSystem != system) (overlaysFor system);
        };

      repoToolExcludedDirs = [
        ".direnv/"
        "patches/"
        "docs/infrastructure-docs/"
      ];

      gitAttributesText =
        "# Generated from flake.nix repoToolExcludedDirs.\n"
        + lib.concatMapStringsSep "\n" (dir: "${dir}** -whitespace") repoToolExcludedDirs
        + "\n";

      treefmtExcludes = map (dir: "${dir}**") repoToolExcludedDirs;
      preCommitExcludes = map (dir: "^${lib.escapeRegex dir}") repoToolExcludedDirs;

      markdownOptions = [
        "--disable"
        "MD013,MD057"
        "--extend-enable"
        "MD060"
        "--config"
        "MD060.style = \"aligned\""
      ];

      treefmtFor =
        system:
        let
          pkgs = pkgsFor { inherit system; };
          typosConfig = pkgs.writeText "typos.toml" ''
            [default.extend-words]
            hass = "hass"
          '';
        in
        treefmt-nix.lib.evalModule pkgs {
          projectRootFile = "flake.nix";

          programs = {
            clang-format.enable = true;
            deadnix.enable = true;
            csharpier.enable = true;
            biome = {
              enable = true;
              formatCommand = "lint";
            };
            nixfmt.enable = true;
            prettier.enable = true;
            qmlformat.enable = true;
            shfmt.enable = true;
            stylua.enable = true;
            taplo.enable = true;
            ruff-check.enable = true;
            ruff-format = {
              enable = true;
              lineLength = 140;
            };
            rumdl-check.enable = true;
            rumdl-format.enable = true;
            shellcheck.enable = true;
            statix = {
              enable = true;
              disabled-lints = [ "repeated_keys" ];
            };
            typos = {
              enable = true;
              configFile = toString typosConfig;
              includes = [
                "*.md"
                "*.inc"
              ];
            };
            yamllint = {
              enable = true;
              settings = {
                extends = "default";
                rules = {
                  comments.min-spaces-from-content = 1;
                  document-start = "disable";
                  line-length = "disable";
                  truthy.check-keys = false;
                };
              };
            };
          };

          settings = {
            excludes = treefmtExcludes;

            formatter = {
              statix.priority = 1;
              csharpier.command = toString (
                pkgs.writeShellScript "csharpier-with-stdin" ''
                  exec ${lib.getExe pkgs.csharpier} "$@" </dev/null
                ''
              );
              nixfmt.priority = 2;
              clang-format = {
                priority = 1;
                includes = lib.mkAfter [
                  "*.cxx"
                  "*.hxx"
                ];
                # mpv's //! shader hook directives must never be reflowed.
                options = [ "--style={BasedOnStyle: LLVM, ReflowComments: Never}" ];
              };
              prettier.priority = 1;
              biome.priority = 2;
              qmlformat.priority = 1;
              qml-lint = {
                command = toString (
                  pkgs.writeShellScript "qmllint-fix" ''
                    set -euo pipefail
                    qmllint=${lib.getExe' pkgs.kdePackages.qtdeclarative "qmllint"}
                    backups=()
                    for file in "$@"; do
                      [[ $file == *.qml ]] || continue
                      if [[ -e $file.bak || -L $file.bak ]]; then
                        echo "Refusing to overwrite $file.bak" >&2
                        exit 1
                      fi
                      backups+=("$file.bak")
                    done
                    "$qmllint" --fix "$@" --max-warnings -1
                    ${lib.getExe' pkgs.coreutils "rm"} -f -- "''${backups[@]}"
                    "$qmllint" "$@"
                  ''
                );
                includes = [ "*.qml" ];
                options = [
                  "--max-warnings"
                  "0"
                  "--ignore-settings"
                  "--only-explicit-categories"
                  "--syntax"
                  "error"
                  "--syntax.duplicate-ids"
                  "error"
                  "--syntax.id-quotation"
                  "warning"
                ];
                priority = 2;
              }
              // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
                options = [
                  "--max-warnings"
                  "0"
                  "-I"
                  "${pkgs.kdePackages.qtdeclarative}/lib/qt-6/qml"
                  "-I"
                  "${pkgs.quickshell}/lib/qt-6/qml"
                  "-I"
                  "${pkgs.desktop-shell-visuals}/lib/qt-6/qml"
                ];
              };
              js-unused-locals = {
                command = lib.getExe' pkgs.eslint "eslint";
                includes = [ "*.js" ];
                options = [
                  "--config"
                  (toString (
                    pkgs.writeText "js-unused-locals.config.mjs" ''
                      export default [{
                        rules: { "no-unused-vars": ["error", { vars: "local", caughtErrors: "none" }] }
                      }, {
                        files: ["**/qml/**/*.js"],
                        languageOptions: { sourceType: "script" }
                      }];
                    ''
                  ))
                ];
                priority = 2;
              };
              quick-lint-js = {
                command = lib.getExe pkgs.quick-lint-js;
                includes = [
                  "*.cjs"
                  "*.js"
                  "*.jsx"
                  "*.mjs"
                  "*.ts"
                  "*.tsx"
                ];
                options = [ "--exit-fail-on=all" ];
                priority = 2;
              };

              ruff-check.options = [
                "--isolated"
                "--select"
                "E,F,I,B,C4,D,N,RET,RUF,SIM,UP,W,PERF,PLE,PIE,RSE,FURB"
                "--ignore"
                "E501"
                "--config"
                ''lint.pydocstyle.convention = "pep257"''
              ];
              ruff-format = {
                priority = 1;
                options = lib.mkAfter [
                  "--config"
                  "format.docstring-code-format = true"
                ];
              };

              prettier = {
                includes = lib.mkAfter [
                  "*.jsonc"
                  "*.code-snippets"
                  "*.code-workspace"
                ];
                excludes = [ "*.md" ];
              };
              rumdl-format = {
                options = markdownOptions;
                includes = lib.mkAfter [ "*.inc" ];
              };
              rumdl-check = {
                options = lib.mkForce (
                  [
                    "check"
                    "--fix"
                  ]
                  ++ markdownOptions
                );
                priority = 2;
              };
              rumdl-fragment-check = {
                command = lib.getExe pkgs.rumdl;
                options = [
                  "check"
                  "--fix"
                  "--disable"
                  "MD013,MD057,MD041"
                  "--extend-enable"
                  "MD060"
                  "--config"
                  ''MD060.style = "aligned"''
                ];
                includes = [ "*.inc" ];
              };
              typos.priority = 1;
              cppcheck = {
                command = lib.getExe' pkgs.cppcheck "cppcheck";
                priority = 2;
                includes = [
                  "*.c"
                  "*.cc"
                  "*.cpp"
                  "*.cxx"
                  "*.h"
                  "*.hh"
                  "*.hpp"
                  "*.hxx"
                ];
                options = [
                  "--library=qt"
                  "--enable=warning,style,performance,portability"
                  "--check-level=exhaustive"
                  "--inconclusive"
                  "--error-exitcode=1"
                  "--quiet"
                ];
              };
              lua-lint = {
                command = lib.getExe pkgs.lua54Packages.luacheck;
                includes = [ "*.lua" ];
                priority = 2;
              };
              actionlint = {
                command = lib.getExe pkgs.actionlint;
                includes = [
                  ".github/workflows/*.yml"
                  ".github/workflows/*.yaml"
                ];
              };
              yamllint.options = lib.mkAfter [ "--strict" ];
              editorconfig-check = {
                command = lib.getExe pkgs.editorconfig-checker;
                options = [
                  "-disable-indent-size"
                  "-fix"
                ];
                includes = [ "*" ];
                excludes = [
                  "*.lock"
                  "*.patch"
                  "*.png"
                  "*.yuck"
                ];
              };
              toml-lint = {
                command = lib.getExe pkgs.taplo;
                options = [ "lint" ];
                includes = [ "*.toml" ];
              };
              nix-query-lint = {
                command = toString (
                  pkgs.writeShellScript "lint-nix-queries" ''
                    exec ${lib.getExe pkgs.neovim} -l ${pkgs.writeText "lint-nix-queries.lua" ''
                      vim.treesitter.language.add("nix", {
                        path = "${pkgs.tree-sitter-grammars.tree-sitter-nix}/parser",
                      })
                      for _, path in ipairs(arg) do
                        local ok, err = pcall(function()
                          local file = assert(io.open(path, "r"))
                          local source = file:read("*a")
                          file:close()
                          vim.treesitter.query.parse("nix", source)
                        end)
                        if not ok then
                          io.stderr:write(path .. ": " .. err .. "\n")
                          os.exit(1)
                        end
                      end
                    ''} "$@" </dev/null
                  ''
                );
                includes = [ ".nvim/queries/nix/*.scm" ];
              };
              csharp-lint = {
                command = lib.getExe pkgs.dotnet-sdk_10;
                options = [
                  "format"
                  "analyzers"
                  "--severity"
                  "warn"
                ];
                includes = [ "*.csproj" ];
                priority = 2;
                # dotnet format accepts one project at a time.
                no-positional-arg-support = true;
              };
            };
          };
        };

      preCommitFor =
        system:
        let
          pkgs = pkgsFor { inherit system; };
        in
        pre-commit-hooks.lib.${system}.run {
          src = self;
          hooks = {
            repo-quality = {
              enable = true;
              name = "Repository formatting and linting";
              entry = "nix build --no-link .#checks.${system}.repo-quality";
              excludes = preCommitExcludes;
              pass_filenames = false;
            };

            staged-whitespace = {
              enable = true;
              name = "Staged whitespace";
              entry = "${lib.getExe pkgs.git} diff --cached --check";
              pass_filenames = false;
              always_run = true;
            };
          };
        };

      mkHost =
        configurationName:
        {
          system,
          hostModule,
          moduleRegistryInput ? moduleRegistry,
          configurationOutputName ? configurationName,
          configurationFlakeSubdirectory ? null,
          extraModules ? [ ],
        }:
        let
          inherit (lib.systems.elaborate system) isDarwin isLinux;
          nativeModules =
            if isDarwin then
              "darwinModules"
            else if isLinux then
              "nixosModules"
            else
              throw "Unsupported host system: ${system}";
          hostFile =
            if builtins.pathExists (hostModule + "/default.nix") then
              hostModule + "/default.nix"
            else
              hostModule;
          host = import hostFile;
          systemConstructor =
            if isDarwin then
              nix-darwin.lib.darwinSystem
            else if isLinux then
              nixpkgs.lib.nixosSystem
            else
              throw "Unsupported host system: ${system}";
        in
        systemConstructor {
          inherit system;
          specialArgs = {
            inherit
              configurationName
              configurationOutputName
              configurationFlakeSubdirectory
              inputs
              system
              ;
            inherit (semantic) editScope extendScope;
            moduleRegistry = moduleRegistryInput;
          };
          modules = [
            ./modules/options
            stylix.${nativeModules}.stylix
            home-manager.${nativeModules}.home-manager
            ({ config, ... }: {
              # Stylix automatically imports its home module only while enabled.
              # Keep the native option schema available to disabled scope definitions.
              home-manager.sharedModules = lib.mkIf (!config.stylix.enable) (
                [ config.stylix.homeManagerIntegration.module ]
                ++ lib.optional config.home-manager.useGlobalPkgs { stylix.overlays.enable = false; }
              );
            })
            ./overlays
            (semantic.rootModule (
              lib.setFunctionArgs (args: (host args) // { _file = toString hostFile; }) (lib.functionArgs host)
            ))
          ]
          ++ lib.optionals isLinux [
            inputs.niks3.nixosModules.niks3
            inputs.niks3.nixosModules.niks3-auto-upload
          ]
          ++ lib.optionals isDarwin [
            inputs.niks3.darwinModules.niks3-auto-upload
          ]
          ++ extraModules;
        };

      hostSpecs = {
        nixos = {
          system = "x86_64-linux";
          hostModule = ./hosts/nixos;
        };

        nixos-arm-parallels = {
          system = "aarch64-linux";
          hostModule = ./hosts/nixos-arm-parallels;
        };

        nixos-orbstack = {
          system = "aarch64-linux";
          hostModule = ./hosts/nixos-orbstack;
        };

        nixos-server = {
          system = "x86_64-linux";
          hostModule = ./hosts/nixos-server;
        };

        nixos-pi = {
          system = "aarch64-linux";
          hostModule = ./hosts/nixos-pi;
        };

        mac = {
          system = "aarch64-darwin";
          hostModule = ./hosts/mac;
        };
      };

      nixosPiImage = mkHost "nixos-pi" (
        hostSpecs.nixos-pi
        // {
          extraModules = [ ./hosts/nixos-pi/image.nix ];
        }
      );

      nixosHostSpecs = lib.filterAttrs (_: spec: (lib.systems.elaborate spec.system).isLinux) hostSpecs;
      darwinHostSpecs = lib.filterAttrs (_: spec: (lib.systems.elaborate spec.system).isDarwin) hostSpecs;

      themeNames = builtins.attrNames (import ./modules/theme/registry.nix { inherit lib; }).variants;

      themedConfigurations =
        specs:
        builtins.listToAttrs (
          lib.concatLists (
            lib.mapAttrsToList (
              configurationName: hostSpec:
              map (
                themeName:
                let
                  outputName = "${configurationName}-${themeName}";
                in
                {
                  name = outputName;
                  value = mkHost configurationName (
                    hostSpec
                    // {
                      extraModules = [ { my.theme.name = lib.mkForce themeName; } ];
                      configurationOutputName = outputName;
                      configurationFlakeSubdirectory = "modules/theme";
                    }
                  );
                }
              ) themeNames
            ) specs
          )
        );
      themedNixosConfigurations = themedConfigurations nixosHostSpecs;
      themedDarwinConfigurations = themedConfigurations darwinHostSpecs;

      docsFor =
        system:
        import ./docs {
          inherit lib semanticScopeOptions;
          pkgs = pkgsFor { inherit system; };
          source = self;
          configurations = self.nixosConfigurations;
          inherit (self) darwinConfigurations;
        };

      # Derive update candidates from the registered overlays and package metadata.
      updatePackagesFor =
        system:
        let
          pkgs = self.lib.pkgsFor { inherit system; };
          names = lib.unique (lib.concatMap (overlay: builtins.attrNames (overlay pkgs pkgs)) pkgs.overlays);
        in
        lib.filterAttrs (
          name: package:
          let
            # Some unrelated nixpkgs overlay attributes fail when forced.
            policy = builtins.tryEval (package.passthru.autoUpdate or null);
          in
          if !policy.success || policy.value == null then
            false
          else
            assert lib.assertMsg (builtins.isBool policy.value)
              "Package ${name}: passthru.autoUpdate must be a Boolean.";
            true
        ) (lib.genAttrs names (name: pkgs.${name}));

      docsCommandsFor =
        system:
        let
          pkgs = pkgsFor { inherit system; };
        in
        {
          build = pkgs.writeShellApplication {
            name = "docs";
            runtimeInputs = [
              pkgs.git
            ];
            text = ''
              repo="$(git rev-parse --show-toplevel)"
              exec nix build "path:$repo#docs" "$@"
            '';
          };
          serve = pkgs.writeShellApplication {
            name = "docs-serve";
            runtimeInputs = [
              pkgs.coreutils
              pkgs.git
              pkgs.mdbook
              pkgs.rsync
              pkgs.watchexec
            ];
            text = builtins.readFile ./scripts/docs-serve.sh;
          };
        };
    in
    {
      lib = {
        inherit semanticScopeOptions themedNixosConfigurations themedDarwinConfigurations;
        pkgsFor =
          {
            system,
            buildSystem ? system,
          }:
          pkgsFor {
            inherit system buildSystem;
            config.allowUnfree = true;
          };
        schemaRegistry = (import ./lib/schemas { inherit inputs lib; }).registry;
        updateablePackages = forAllSystems (system: builtins.attrNames (updatePackagesFor system));
        routinePackageUpdates = forAllSystems (
          system:
          lib.filter (name: (updatePackagesFor system).${name}.passthru.autoUpdate) (
            builtins.attrNames (updatePackagesFor system)
          )
        );
      };

      formatter = forAllSystems (system: (treefmtFor system).config.build.wrapper);

      packages = forAllSystems (
        system:
        let
          generatedDocs = docsFor system;
        in
        {
          docs = generatedDocs.book;
          docs-source = generatedDocs.docsSource;
          nixos-pi-image = nixosPiImage.config.system.build.sdImage.overrideAttrs (old: {
            # Nixpkgs's SD-image builder copies partitions in 512-byte blocks.
            buildCommand =
              assert lib.assertMsg
                (lib.hasInfix "dd conv=notrunc if=$root_fs of=$img seek=$START count=$SECTORS" old.buildCommand)
                "The SD-image copy logic changed upstream; review the Pi image optimization";
              builtins.replaceStrings
                [
                  "dd conv=notrunc if=$root_fs of=$img seek=$START count=$SECTORS"
                  "dd conv=notrunc if=firmware_part.img of=$img seek=$START count=$SECTORS"
                ]
                [
                  "dd conv=notrunc if=$root_fs of=$img bs=4M seek=$((START * 512)) count=$((SECTORS * 512)) oflag=seek_bytes iflag=count_bytes"
                  "dd conv=notrunc if=firmware_part.img of=$img bs=4M seek=$((START * 512)) count=$((SECTORS * 512)) oflag=seek_bytes iflag=count_bytes"
                ]
                old.buildCommand;
          });
        }
        // updatePackagesFor system
      );

      devShells = forAllSystems (
        system:
        let
          pkgs = pkgsFor { inherit system; };
          treefmt = treefmtFor system;
          neovimGrammarPackage = pkgs.vimPlugins.nvim-treesitter.withAllGrammars;
          neovimGrammarRuntime = pkgs.buildEnv {
            name = "neovim-grammar-runtime";
            paths = [ neovimGrammarPackage ] ++ neovimGrammarPackage.passthru.dependencies;
          };
          neovimRuntime = [
            pkgs.vimPlugins.otter-nvim
            pkgs.vimPlugins.nvim-lspconfig
            neovimGrammarRuntime
          ];
          preCommit = preCommitFor system;
          docsCommands = docsCommandsFor system;
          repoOptionsFzf = pkgs.writeShellApplication {
            name = "nf";
            runtimeInputs = with pkgs; [
              fzf
              coreutils
              git
              jq
            ];
            text = ''
              repo="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
              NIX_OPTIONS_FZF_CMD_NAME="''${0##*/}" exec "$repo/scripts/nix-options-fzf.sh" "$@"
            '';
          };

          formatRepo = pkgs.writeShellScriptBin "f" ''
            exec ${lib.getExe treefmt.config.build.wrapper} "$@"
          '';
          checkRepo = pkgs.writeShellScriptBin "c" ''
            exec nix flake check "$@"
          '';
          checkRepoAll = pkgs.writeShellScriptBin "ca" ''
            exec nix flake check --all-systems --no-build "$@"
          '';

          commonTools =
            with pkgs;
            [
              nixfmt
              nixd
              lua-language-server
              basedpyright
              bash-language-server
              yaml-language-server
              vscode-langservers-extracted
              marksman
              typescript-language-server
              typescript
              csharp-ls
              taplo
              lemminx
              statix
              deadnix
              nixdoc
              jq
              skopeo
            ]
            ++ [
              checkRepo
              checkRepoAll
              formatRepo
              repoOptionsFzf
              treefmt.config.build.wrapper
              docsCommands.build
              docsCommands.serve
            ];

          vscodePkg = pkgs.vscodium or (pkgs.vscode or null);
          shellArgs = {
            packages = commonTools;
            NVIM_PROJECT_RUNTIMEPATH = lib.concatStringsSep "," (map toString neovimRuntime);
            NVIM_PROJECT_LSP_PATH = lib.makeBinPath commonTools;
            NVIM_PROJECT_SYSTEM = system;
            inherit (preCommit) shellHook;
          };
        in
        {
          default = pkgs.mkShell shellArgs;
          vscode = pkgs.mkShell (
            shellArgs
            // {
              packages = commonTools ++ lib.optionals (vscodePkg != null) [ vscodePkg ];
            }
          );
        }
      );

      checks = forAllSystems (
        system:
        let
          pkgs = pkgsFor { inherit system; };
          treefmt = treefmtFor system;
          semanticTest = import ./tests/semantic-scopes.nix { inherit inputs system; };
          semanticPortabilityTest = import ./tests/semantic-system-portability.nix { inherit inputs; };
          semanticOptionsTest = import ./tests/semantic-options.nix {
            inherit inputs;
            configurations = self.nixosConfigurations // self.darwinConfigurations;
          };
          serverAppStandardsTest = import ./tests/server-app-standards.nix {
            inherit inputs;
            configuration = self.nixosConfigurations.nixos-server;
          };
        in
        {
          nixos-eval = builtins.deepSeq (builtins.mapAttrs (
            _: host: host.config.system.build.bootStage2.drvPath
          ) self.nixosConfigurations) pkgs.emptyFile;
          nixos-pi-image-eval = builtins.seq nixosPiImage.config.system.build.sdImage.drvPath pkgs.emptyFile;
          docs = self.packages.${system}.docs;
          repo-quality = treefmt.config.build.check self;
          system-update =
            pkgs.runCommand "system-update-tests"
              {
                nativeBuildInputs = with pkgs; [
                  bash
                  coreutils
                  git
                  jq
                  python3
                ];
              }
              ''
                export HOME="$TMPDIR/home"
                mkdir -p "$HOME"
                bash ${./tests/system-update.sh} ${./scripts/system-update.sh}
                UPDATE_VERSION_SCRIPT=${./scripts/update-version.py} python3 -B ${./tests/test_update_version.py}
                touch "$out"
              '';
          schema-update =
            pkgs.runCommand "schema-update-tests"
              {
                nativeBuildInputs = with pkgs; [
                  bash
                  coreutils
                  git
                  jq
                ];
              }
              ''
                export HOME="$TMPDIR/home"
                mkdir -p "$HOME"
                bash ${./tests/update-schemas.sh} ${./scripts/update-schemas.sh}
                touch "$out"
              '';
          container-lock-update =
            pkgs.runCommand "container-lock-update-tests"
              {
                nativeBuildInputs = with pkgs; [
                  bash
                  coreutils
                  diffutils
                  git
                  jq
                ];
              }
              ''
                export HOME="$TMPDIR/home"
                mkdir -p "$HOME"
                bash ${./tests/update-container-lock.sh} ${./scripts/update-container-lock.sh}
                touch "$out"
              '';
          git-attributes =
            assert lib.assertMsg (
              builtins.readFile ./.gitattributes == gitAttributesText
            ) "Stale .gitattributes; run nix run .#update-git-attributes";
            pkgs.emptyFile;
          theme-set =
            pkgs.runCommand "theme-set-tests"
              {
                nativeBuildInputs = with pkgs; [
                  python3
                  bash
                  flock
                  fzf
                  jq
                ];
              }
              ''
                export HOME="$TMPDIR"
                export THEME_SET_SOURCE=${./modules/theme/theme-set.sh}
                python3 ${./tests/test-theme-set.py}
                touch "$out"
              '';
          server-app-standards = builtins.seq serverAppStandardsTest pkgs.emptyFile;
          semantic-system-portability = builtins.seq semanticPortabilityTest pkgs.emptyFile;
          semantic-options = builtins.seq semanticOptionsTest pkgs.emptyFile;
          option-host-discovery =
            pkgs.runCommand "option-host-discovery-tests"
              {
                nativeBuildInputs = with pkgs; [
                  bash
                  coreutils
                  git
                  jq
                  gawk
                  gnugrep
                  gnused
                ];
              }
              ''
                export HOME="$TMPDIR/home"
                mkdir -p "$HOME" scripts tests
                cp ${./scripts/nix-options-fzf.sh} scripts/nix-options-fzf.sh
                cp ${./tests/nix-options-fzf.sh} tests/nix-options-fzf.sh
                chmod +x scripts/nix-options-fzf.sh
                patchShebangs scripts
                git init -q
                bash tests/nix-options-fzf.sh
                touch "$out"
              '';
        }
        // lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
          darwin-eval = builtins.deepSeq (builtins.mapAttrs (
            _: host: host.config.system.build.toplevel.drvPath
          ) self.darwinConfigurations) pkgs.emptyFile;
        }
        // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
          desktop-tests =
            pkgs.runCommand "desktop-tests"
              {
                nativeBuildInputs = with pkgs; [
                  nodejs
                  nix
                  jq
                  imagemagick
                  glslang
                  util-linux
                  (python3.withPackages (ps: [
                    ps.pyyaml
                    ps.keymap-drawer
                    ps.json5
                    ps.watchdog
                    ps.pexpect
                    ps.dbus-next
                  ]))
                ];
              }
              ''
                export HOME="$TMPDIR/home"
                export NIX_CONFIG='experimental-features = nix-command flakes'
                mkdir -p "$HOME"
                cd ${self.outPath}
                python3 tests/test-lyrics-contracts.py
                node --test tests/test-lyrics-clock.js
                node --test tests/test-notification-journal.js
                python3 tests/test-desktop-capture.py
                python3 tests/test-wallpaper-apply.py
                python3 tests/test-desktop-process-safety.py
                python3 tests/test-window-rule-contracts.py
                python3 tests/test-shortcut-collisions.py
                node --test tests/test-controls-shortcuts.js
                python3 tests/test-keyboard-profiles.py
                node --test tests/test-keyboard-shortcuts.js
                python3 tests/test-clipboard-contracts.py
                python3 tests/test-bitwarden-contracts.py
                python3 tests/test-palette-index-contracts.py
                python3 tests/test-palette-watcher.py
                python3 tests/test-screen-effect-compilation.py glslangValidator
                touch "$out"
              '';
          shell-access =
            pkgs.runCommand "shell-access-tests"
              {
                nativeBuildInputs = with pkgs; [
                  python3
                  bash
                  procps
                ];
              }
              ''
                export HOME="$TMPDIR"
                python3 ${./tests/test-chatgpt-shell-access.py} ${./modules/server-apps/agent-tools/chatgpt-shell-access/chatgpt-shell-access.py}
                touch "$out"
              '';
          roaming-dns-build =
            let
              matchingHost = lib.findFirst (host: host.pkgs.stdenv.hostPlatform.system == system) null (
                builtins.attrValues self.nixosConfigurations
              );
            in
            matchingHost.pkgs.technitium-roaming-dns;
          roaming-dns-tests = pkgs.callPackage ./tests/technitium-roaming { };
          tailscale-auth = import ./tests/tailscale-auth.nix {
            configuration = self.nixosConfigurations.nixos-server;
            inherit pkgs lib;
          };
          nixos-server-vm-eval = builtins.seq self.nixosConfigurations.nixos-server.config.system.build.vm.drvPath pkgs.emptyFile;
          semantic-scopes = builtins.seq semanticTest pkgs.emptyFile;
        }
      );

      apps = forAllSystems (
        system:
        let
          pkgs = pkgsFor { inherit system; };
          treefmt = treefmtFor system;
          docsCommands = docsCommandsFor system;
          plasmaRc2nix = lib.attrByPath [ system "rc2nix" ] null inputs.plasma-manager.packages;

          updateContainerLock = pkgs.writeShellApplication {
            name = "update-container-lock";
            runtimeInputs = with pkgs; [
              coreutils
              diffutils
              git
              jq
              skopeo
            ];
            text = builtins.readFile ./scripts/update-container-lock.sh;
          };

          updateSchemas = pkgs.writeShellApplication {
            name = "update-schemas";
            runtimeInputs = with pkgs; [
              git
              jq
            ];
            text = builtins.readFile ./scripts/update-schemas.sh;
          };

          buildSystems = pkgs.writeShellApplication {
            name = "build-systems";
            runtimeInputs = [
              pkgs.git
              pkgs.jq
              pkgs.rom
            ];
            text = builtins.readFile ./scripts/build-systems.sh;
          };

          systemUpdate = pkgs.writeShellApplication {
            name = "system-update";
            runtimeInputs = [
              pkgs.fzf
              pkgs.git
              pkgs.jq
              updateContainerLock
              updateSchemas
              pkgs.nix-update
              pkgs.python3
            ];
            text = builtins.readFile ./scripts/system-update.sh;
          };

          systemDiff = pkgs.writeShellApplication {
            name = "system-diff";
            runtimeInputs = [
              pkgs.coreutils
              pkgs.fzf
              pkgs.git
              pkgs.glow
              pkgs.jq
              pkgs.rumdl
            ];
            text = ''
              format_markdown() {
                if ! rumdl fmt --quiet --stderr ${lib.escapeShellArgs markdownOptions} - 2>"$tmpdir/formatter.log"; then
                  cat "$tmpdir/formatter.log" >&2
                  return 1
                fi
              }
            ''
            + builtins.readFile ./scripts/system-diff.sh;
          };

          updatePlasma =
            if plasmaRc2nix == null then
              null
            else
              pkgs.writeShellApplication {
                name = "update-plasma";
                runtimeInputs = [
                  pkgs.coreutils
                  pkgs.git
                  treefmt.config.build.wrapper
                  plasmaRc2nix
                ];
                text = ''
                  repo="$(git rev-parse --show-toplevel)"
                  target="$repo/modules/desktop/plasma/generated.nix"
                  tmpdir="$(mktemp -d "$repo/modules/desktop/plasma/.generated.XXXXXX")"
                  trap 'rm -rf -- "$tmpdir"' EXIT

                  rc2nix > "$tmpdir/generated.nix"
                  treefmt "$tmpdir/generated.nix"
                  mv -- "$tmpdir/generated.nix" "$target"
                '';
              };

          themeWarm = pkgs.writeShellApplication {
            name = "theme-warm";
            runtimeInputs = [
              pkgs.coreutils
            ]
            ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.systemd ];
            text = ''
              background=false
              maxConfigs=6
              while [ "$#" -gt 0 ]; do
                case "$1" in
                  -b|--background) background=true; shift ;;
                  --max-configs)
                    if [ "$#" -lt 2 ] || [[ ! "$2" =~ ^(0|[1-9][0-9]*)$ ]]; then
                      echo "Expected a non-negative number after --max-configs (0 means unlimited)" >&2
                      exit 2
                    fi
                    maxConfigs="$2"
                    shift 2
                    ;;
                  *) break ;;
                esac
              done
              host="$(hostname -s)"
              if [ "$#" -gt 0 ] && [[ "$1" != -* ]]; then
                host="$1"
                shift
              fi
              case "$host" in
                ${
                  lib.concatStringsSep "|" (
                    lib.attrNames (lib.filterAttrs (_: spec: spec.system == system) hostSpecs)
                  )
                }) ;;
                *) printf 'Unknown host for ${system}: %s\n' "$host" >&2; exit 2 ;;
              esac

              cacheDir="''${XDG_STATE_HOME:-$HOME/.local/state}/nix-theme-warm/$host"
              mkdir -p "$cacheDir"
              if [ "$background" = true ]; then
                ${lib.optionalString pkgs.stdenv.hostPlatform.isLinux ''
                  exec systemd-run --user --collect --unit=nix-theme-warm \
                    --property=Nice=10 --property=IOSchedulingClass=idle \
                    -- "$0" --max-configs "$maxConfigs" "$host" "$@"
                ''}
                ${lib.optionalString pkgs.stdenv.hostPlatform.isDarwin ''
                  exec launchctl submit -l nix-theme-warm \
                    -o "$cacheDir/warm.log" -e "$cacheDir/warm.err" \
                    -- "$0" --max-configs "$maxConfigs" "$host" "$@"
                ''}
              fi

              staging="$(mktemp -d)"
              trap 'rm -rf -- "$staging"' EXIT
              targets=()
              batch=0
              buildBatch() {
                nix build "$@" --out-link "$staging/batch-$batch" "''${targets[@]}"
                targets=()
                batch=$((batch + 1))
              }
              for theme in ${lib.escapeShellArgs themeNames}; do
                targets+=("path:${self.outPath}#lib.${
                  if pkgs.stdenv.hostPlatform.isDarwin then
                    "themedDarwinConfigurations"
                  else
                    "themedNixosConfigurations"
                }.$host-$theme.config.system.build.toplevel")
                if [ "$maxConfigs" -ne 0 ] && [ "''${#targets[@]}" -ge "$maxConfigs" ]; then
                  buildBatch "$@"
                fi
              done
              if [ "''${#targets[@]}" -gt 0 ]; then
                buildBatch "$@"
              fi

              # Publish only complete warm runs; remove superseded GC roots.
              for link in "$staging"/batch-*; do
                nix-store --realise --add-root "$cacheDir/''${link##*/}" "$(readlink "$link")" > /dev/null
              done
              for link in "$cacheDir"/*; do
                [ -L "$link" ] || continue
                [ -L "$staging/''${link##*/}" ] || rm -- "$link"
              done
              printf '%s\n' ${lib.escapeShellArg (toString self.outPath)} > "$cacheDir/.revision.$$"
              mv -- "$cacheDir/.revision.$$" "$cacheDir/.revision"
            '';
          };

          vscodePkg = pkgs.vscodium or (pkgs.vscode or null);
        in
        {
          docs-serve = {
            type = "app";
            program = lib.getExe docsCommands.serve;
            meta.description = "Build and live-preview the generated repository manual";
          };
          build-systems = {
            type = "app";
            program = lib.getExe buildSystems;
            meta.description = "Build all system configurations";
          };
          system-update = {
            type = "app";
            program = lib.getExe systemUpdate;
            meta.description = "Update inputs, packages, schemas and containers, then check the flake";
          };
          system-diff = {
            type = "app";
            program = lib.getExe systemDiff;
            meta.description = "Compare evaluated system and Home Manager packages";
          };
          update-git-attributes = {
            type = "app";
            program = lib.getExe (
              pkgs.writeShellApplication {
                name = "update-git-attributes";
                runtimeInputs = [ pkgs.git ];
                text = ''
                  cp ${pkgs.writeText "gitattributes" gitAttributesText} "$(git rev-parse --show-toplevel)/.gitattributes"
                '';
              }
            );
            meta.description = "Regenerate .gitattributes from repository tool exclusions";
          };
          update-schemas = {
            type = "app";
            program = lib.getExe updateSchemas;
            meta.description = "Refresh generated schemas for locked upstream revisions";
          };
          update-container-lock = {
            type = "app";
            program = lib.getExe updateContainerLock;
            meta.description = "Refresh immutable OCI container image digests";
          };
          theme-set = {
            type = "app";
            program = lib.getExe (
              import ./modules/theme/package.nix {
                inherit lib pkgs;
                repoPath = self.outPath;
                allowedHosts = lib.attrNames (lib.filterAttrs (_: spec: spec.system == system) hostSpecs);
              }
            );
            meta.description = "Select and activate registered system themes";
          };
          theme-warm = {
            type = "app";
            program = lib.getExe themeWarm;
            meta.description = "Build and retain every registered theme for this host";
          };
        }
        // lib.optionalAttrs (updatePlasma != null) {
          update-plasma = {
            type = "app";
            program = lib.getExe updatePlasma;
            meta.description = "Regenerate Plasma Manager configuration with pinned rc2nix and treefmt";
          };
        }
        // lib.optionalAttrs (vscodePkg != null) {
          code = {
            type = "app";
            program = lib.getExe vscodePkg;
            meta.description = "Launch the configured VS Code-compatible editor";
          };
        }
      );
      darwinConfigurations = lib.mapAttrs mkHost darwinHostSpecs;
      nixosConfigurations = lib.mapAttrs mkHost nixosHostSpecs;
    };
}
