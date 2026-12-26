{
  lib,
  pkgs,
  config,
  ...
}:

let
  # Option constraints also govern runtime controls and backend validation.
  constraints = {
    appearance = {
      textScale = {
        min = 0.75;
        max = 2.0;
        step = 0.05;
      };
      interfaceSpacingPx = {
        min = 2.5;
        max = 6.5;
        step = 0.25;
      };
      wallpaperResizeMode = {
        values = [
          "fit"
          "crop"
        ];
      };
      screenEffectsEnabled.keys = [
        "vhs"
        "crt"
        "glitch"
        "monochrome"
        "comfort"
        "shake"
        "motionBlur"
      ];
      screenFxTuning = {
        shake = {
          strength = {
            min = 0.15;
            max = 5.0;
          };
          sensitivity = {
            min = 0.4;
            max = 3.0;
          };
          minimumBass = {
            min = 0.1;
            max = 0.95;
          };
          decay = {
            min = 0.05;
            max = 0.5;
          };
        };
        motionBlur = {
          exposure = {
            min = 0.0;
            max = 1.0;
          };
        };
      };
      screenEffectTuning = {
        intensity = {
          min = 0.0;
          max = 1.0;
        };
        shape = {
          min = 0.0;
          max = 1.0;
        };
        color = {
          min = 0.0;
          max = 1.0;
        };
        texture = {
          min = 0.0;
          max = 1.0;
        };
        lines = {
          min = 0.0;
          max = 1.0;
        };
        speed = {
          min = 0.25;
          max = 2.5;
        };
        artifacts = {
          min = 0.0;
          max = 1.0;
        };
      };
      atmosphereMode.values = [
        "aurora"
        "liquid"
        "nebula"
        "ripples"
        "geometry"
        "flow"
        "prism"
      ];
      atmosphereOpacity = {
        min = 0.15;
        max = 1.0;
      };
      atmosphereSpeed = {
        min = 0.25;
        max = 2.0;
      };
      musicReactiveSensitivity = {
        min = 0.4;
        max = 3.0;
      };
      musicReactiveAttack = {
        min = 0.5;
        max = 2.5;
      };
      musicReactiveRelease = {
        min = 0.4;
        max = 2.5;
      };
      musicReactiveSmoothing = {
        min = 0.0;
        max = 0.9;
      };
      musicReactiveIntensity = {
        min = 0.25;
        max = 2.0;
      };
      musicReactiveEmphasis = {
        values = [
          "balanced"
          "bass"
          "mid"
          "treble"
        ];
      };
      spectrumSensitivity = {
        min = 0.4;
        max = 3.0;
      };
      spectrumAttack = {
        min = 0.25;
        max = 2.5;
      };
      spectrumRelease = {
        min = 0.25;
        max = 2.5;
      };
      spectrumDensity = {
        min = 0.375;
        max = 1.5;
      };
      spectrumOpacity = {
        min = 0.25;
        max = 1.0;
      };
      barIslandHeight = {
        integer = true;
        min = 44;
        max = 60;
      };
      frameThickness = {
        integer = true;
        min = 18;
        max = 36;
      };
      windowOpacity = {
        min = 0.2;
        max = 1.0;
      };
      glassOpacity = {
        min = 0.2;
        max = 1.0;
      };
      vhsIntensity = {
        min = 0.0;
        max = 1.0;
      };
      vhsTracking = {
        min = 0.0;
        max = 1.0;
      };
      vhsChroma = {
        min = 0.0;
        max = 1.0;
      };
      vhsNoise = {
        min = 0.0;
        max = 1.0;
      };
      vhsScanlines = {
        min = 0.0;
        max = 1.0;
      };
      vhsDropouts = {
        min = 0.0;
        max = 1.0;
      };
      vhsSpeed = {
        min = 0.25;
        max = 2.5;
      };
      spectrumSurfaces = [
        {
          key = "wallpaperVisualizerMode";
          enabledKey = "wallpaperSpectrumEnabled";
          title = "Wallpaper";
        }
        {
          key = "islandVisualizerMode";
          enabledKey = "islandVisualizerEnabled";
          title = "Media island";
        }
        {
          key = "controlsVisualizerMode";
          enabledKey = "controlsVisualizerEnabled";
          title = "Controls media";
        }
        {
          key = "mediaVisualizerMode";
          enabledKey = "mediaVisualizerEnabled";
          title = "Now Playing";
        }
      ];
      mediaVisualizerMode.values = [
        "bars"
        "curve"
        "radial"
      ];
      wallpaperVisualizerMode = constraints.appearance.mediaVisualizerMode;
      islandVisualizerMode = constraints.appearance.mediaVisualizerMode;
      controlsVisualizerMode = constraints.appearance.mediaVisualizerMode;
      lyricsTimingOffsetMs = {
        min = -5000;
        max = 5000;
      };
      lyricsHighlightMode.values = [
        "word"
        "line"
        "off"
      ];
      lyricsHighlightColorMode.values = [
        "neutral"
        "theme"
        "custom"
      ];
      lyricsWordMovement = {
        min = 0.0;
        max = 3.0;
        step = 0.1;
      };
      lyricsFontScale = {
        min = 0.7;
        max = 2.5;
        step = 0.05;
      };
      lyricsLineSpacing = {
        min = 1.0;
        max = 2.5;
        step = 0.05;
      };
      lyricsContextLines = {
        min = 0;
        max = 4;
        step = 1;
      };
      lyricsWidth = {
        min = 0.3;
        max = 1.0;
        step = 0.05;
      };
      lyricsHeight = {
        min = 0.2;
        max = 1.0;
        step = 0.05;
      };
      lyricsBackdropOpacity = {
        min = 0.0;
        max = 0.7;
        step = 0.05;
      };
      lyricsShadowOpacity = {
        min = 0.0;
        max = 1.0;
        step = 0.05;
      };
      lyricsShadowBlur = {
        min = 0.0;
        max = 1.0;
        step = 0.05;
      };
      lyricsPosition.values = [
        "top"
        "center"
        "bottom"
      ];
      lyricsAlignment.values = [
        "left"
        "center"
        "right"
      ];
      mediaSeekSeconds = {
        min = 1;
        max = 3600;
        values = [
          5
          10
          15
          30
          60
        ];
      };
    };
    wallpaperRotation = {
      mode = {
        values = [
          "off"
          "interval"
          "dayNight"
        ];
      };
      intervalMinutes = {
        min = 1;
        max = 525600;
        values = [
          5
          15
          30
          60
          120
        ];
      };
      dayStart = {
        min = 0;
        max = 1439;
      };
      nightStart = {
        min = 0;
        max = 1439;
      };
    };
    captureEncoding = {
      imageFormat = {
        values = [
          "png"
          "jpg"
        ];
      };
      jpegQuality = {
        values = [
          75
          85
          95
        ];
      };
      videoFormat = {
        values = [
          "mp4"
          "mkv"
        ];
      };
      codec = {
        values = [
          "libx264"
          "libx265"
        ];
      };
      frameRate = {
        values = [
          0
          30
          60
          120
        ];
      };
      videoQuality = {
        values = [
          18
          23
          28
        ];
      };
      countdown = {
        values = [
          0
          3
          5
          10
        ];
      };
      audio = {
        values = [
          "none"
          "system"
          "microphone"
        ];
      };
    };
    notificationQuietHours = {
      startMinute = {
        min = 0;
        max = 1439;
        step = 15;
      };
      endMinute = {
        min = 0;
        max = 1439;
        step = 15;
      };
      days = {
        min = 0;
        max = 127;
      };
    };
    nightLight = {
      mode = {
        values = [
          "off"
          "manual"
          "custom"
          "solar"
        ];
      };
      temperature = {
        min = 2500;
        max = 6500;
        step = 100;
        shortcutStep = 500;
      };
      startMinute = {
        min = 0;
        max = 1439;
        step = 15;
      };
      endMinute = {
        min = 0;
        max = 1439;
        step = 15;
      };
      days = {
        min = 0;
        max = 127;
      };
      transitionMinutes = {
        min = 0;
        max = 60;
      };
    };
    resourceSampling = {
      intervalSeconds = {
        min = 1;
        max = 60;
        values = [
          1
          2
          5
        ];
      };
      historyLength = {
        min = 10;
        max = 1200;
        values = [
          30
          60
          120
        ];
      };
    };
    weather.units.values = [
      "metric"
      "imperial"
    ];
    motion = {
      durationMultiplier = {
        min = 0.75;
        max = 1.5;
      };
    };
  };

  sessionTarget = "wayland-session@hyprland.desktop.target";

  resourceProbe = pkgs.writeShellApplication {
    name = "desktop-shell-resource-probe";
    text = builtins.readFile ./scripts/resource-probe.sh;
  };

  inputSettings = pkgs.writeShellApplication {
    name = "desktop-shell-input-settings";
    runtimeInputs = [ config.programs.hyprland.package ];
    text = ''exec ${lib.getExe pkgs.python3} ${./scripts/input-settings.py} "$@"'';
  };

  resourceProcess = pkgs.writeShellApplication {
    name = "desktop-shell-resource-process";
    runtimeInputs = [ pkgs.procps ];
    text = ''exec ${
      lib.getExe (pkgs.python3.withPackages (ps: [ ps.dbus-next ]))
    } ${./scripts/resource-process.py} "$@"'';
  };

  portalPermissions = pkgs.writeShellApplication {
    name = "desktop-shell-portal-permissions";
    text = ''exec ${
      lib.getExe (pkgs.python3.withPackages (packages: [ packages.dbus-next ]))
    } ${./scripts/portal-permissions.py} "$@"'';
  };

  palettePython = pkgs.python3.withPackages (packages: [ packages.watchdog ]);

  paletteSearch = pkgs.writeShellApplication {
    name = "desktop-shell-palette-search";
    runtimeInputs = [
      palettePython
      pkgs.glib
    ];
    text = ''
      exec ${lib.getExe palettePython} ${./scripts/palette-search.py} "$@"
    '';
  };

  inherit (config.my.desktop.hyprland.shell)
    quicklinks
    fileSearchRoots
    snippets
    appearance
    wallpaperRotation
    captureLocations
    captureFreezeEnabled
    captureEncoding
    notificationApplications
    notificationsSilent
    notificationQuietHours
    notificationsPresentation
    notificationsHistoryEnabled
    nightLight
    weatherUnits
    weatherLocation
    animationsEnabled
    shellMotionSpeed
    adjustmentSteps
    resourceSampling
    restoreWindowsOnExit
    textScale
    videoWallpaper
    ;
in
{
  options.my.desktop.hyprland.shell.quicklinks = lib.mkOption {
    type = lib.types.listOf (
      lib.types.submodule {
        options = {
          name = lib.mkOption {
            type = lib.types.str;
            description = "Display name of the search provider.";
          };
          alias = lib.mkOption {
            type = lib.types.str;
            description = "Short command-palette abbreviation that activates the provider.";
          };
          url = lib.mkOption {
            type = lib.types.str;
            description = "URL template with a {query} placeholder.";
          };
          keywords = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            description = "Additional search terms for the provider.";
          };
          browser = lib.mkOption {
            type = lib.types.str;
            default = "";
            description = "Preferred browser identifier; empty uses the default browser.";
          };
        };
      }
    );
    description = "Website search providers for the command palette.";
    default = [
      {
        name = "Search Nix Packages";
        alias = "np";
        url = "https://search.nixos.org/packages?query={query}";
        keywords = [
          "nixpkgs"
          "packages"
        ];
      }
      {
        name = "Search NixOS Options";
        alias = "no";
        url = "https://search.nixos.org/options?query={query}";
        keywords = [
          "nixos"
          "options"
        ];
      }
      {
        name = "Search NixOS Wiki";
        alias = "nw";
        url = "https://wiki.nixos.org/w/index.php?search={query}";
        keywords = [
          "nixos"
          "wiki"
        ];
      }
      {
        name = "Search ArchWiki";
        alias = "aw";
        url = "https://wiki.archlinux.org/index.php?search={query}";
        keywords = [
          "linux"
          "arch"
          "documentation"
        ];
      }
      {
        name = "Search Linux Man Pages";
        alias = "man";
        url = "https://www.mankier.com/search?q={query}";
        keywords = [
          "manual"
          "linux"
          "manpages"
        ];
      }
      {
        name = "Search GitHub";
        alias = "gh";
        url = "https://github.com/search?q={query}";
        keywords = [
          "repositories"
          "code"
        ];
      }
      {
        name = "Search GitHub Code";
        alias = "ghc";
        url = "https://github.com/search?type=code&q={query}";
        keywords = [
          "code"
          "repositories"
        ];
      }
      {
        name = "Search GitLab";
        alias = "gl";
        url = "https://gitlab.com/search?search={query}";
        keywords = [
          "repositories"
          "code"
        ];
      }
      {
        name = "Search MDN";
        alias = "mdn";
        url = "https://developer.mozilla.org/en-US/search?q={query}";
        keywords = [
          "web"
          "javascript"
          "css"
        ];
      }
      {
        name = "Search Stack Overflow";
        alias = "so";
        url = "https://stackoverflow.com/search?q={query}";
        keywords = [
          "questions"
          "programming"
        ];
      }
      {
        name = "Search crates.io";
        alias = "crates";
        url = "https://crates.io/search?q={query}";
        keywords = [
          "rust"
          "packages"
        ];
      }
      {
        name = "Search docs.rs";
        alias = "docsrs";
        url = "https://docs.rs/releases/search?query={query}";
        keywords = [
          "rust"
          "documentation"
        ];
      }
      {
        name = "Search PyPI";
        alias = "pypi";
        url = "https://pypi.org/search/?q={query}";
        keywords = [
          "python"
          "packages"
        ];
      }
      {
        name = "Search npm";
        alias = "npm";
        url = "https://www.npmjs.com/search?q={query}";
        keywords = [
          "javascript"
          "packages"
        ];
      }
      {
        name = "Search Homebrew";
        alias = "brew";
        url = "https://formulae.brew.sh/search/?q={query}";
        keywords = [
          "macos"
          "packages"
        ];
      }
      {
        name = "Search Docker Hub";
        alias = "docker";
        url = "https://hub.docker.com/search?q={query}";
        keywords = [
          "containers"
          "images"
        ];
      }
      {
        name = "Search DuckDuckGo";
        alias = "ddg";
        url = "https://duckduckgo.com/?q={query}";
        keywords = [
          "web"
          "search"
        ];
      }
      {
        name = "Search Google";
        alias = "gg";
        url = "https://www.google.com/search?q={query}";
        keywords = [
          "web"
          "search"
        ];
      }
      {
        name = "Search Bing";
        alias = "bing";
        url = "https://www.bing.com/search?q={query}";
        keywords = [
          "web"
          "search"
        ];
      }
      {
        name = "Search Kagi";
        alias = "kagi";
        url = "https://kagi.com/search?q={query}";
        keywords = [
          "web"
          "search"
        ];
      }
      {
        name = "Search Wikipedia";
        alias = "wiki";
        url = "https://en.wikipedia.org/w/index.php?search={query}";
        keywords = [ "encyclopedia" ];
      }
      {
        name = "Search Wiktionary";
        alias = "wikt";
        url = "https://en.wiktionary.org/w/index.php?search={query}";
        keywords = [ "dictionary" ];
      }
      {
        name = "Search Google Scholar";
        alias = "scholar";
        url = "https://scholar.google.com/scholar?q={query}";
        keywords = [
          "research"
          "academic"
        ];
      }
      {
        name = "Search arXiv";
        alias = "arxiv";
        url = "https://arxiv.org/search/?query={query}&searchtype=all";
        keywords = [
          "papers"
          "research"
        ];
      }
      {
        name = "Search YouTube";
        alias = "yt";
        url = "https://www.youtube.com/results?search_query={query}";
        keywords = [ "videos" ];
      }
      {
        name = "Search Reddit";
        alias = "rd";
        url = "https://www.reddit.com/search/?q={query}";
        keywords = [
          "community"
          "discussions"
        ];
      }
      {
        name = "Search IMDb";
        alias = "imdb";
        url = "https://www.imdb.com/find/?q={query}";
        keywords = [
          "movies"
          "television"
        ];
      }
      {
        name = "Search OpenStreetMap";
        alias = "osm";
        url = "https://www.openstreetmap.org/search?query={query}";
        keywords = [
          "maps"
          "places"
        ];
      }
      {
        name = "Translate with Google";
        alias = "trans";
        url = "https://translate.google.com/?sl=auto&tl=en&text={query}&op=translate";
        keywords = [
          "translation"
          "language"
        ];
      }
    ];
  };

  options.my.desktop.hyprland.shell.fileSearchRoots = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [
      "Documents"
      "Downloads"
      "Desktop"
      "Projects"
      "repos"
      "src"
      "Uni"
    ];
    description = "Search roots relative to the home directory, or absolute paths, for the private palette index.";
  };

  options.my.desktop.hyprland.shell.snippets = lib.mkOption {
    type = lib.types.listOf (
      lib.types.submodule {
        options = {
          name = lib.mkOption {
            type = lib.types.str;
            description = "Display name of the snippet.";
          };
          text = lib.mkOption {
            type = lib.types.str;
            description = "Text inserted when the snippet is selected.";
          };
          keywords = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            description = "Additional search terms for the snippet.";
          };
        };
      }
    );
    default = [ ];
    description = "Default snippets. Entries in snippets.json take precedence.";
  };

  options.my.desktop.hyprland.shell.appearance = lib.mkOption {
    type = lib.types.submodule {
      options = {
        showActionNames = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Show action names alongside glyphs and keyhints across the desktop.";
        };
        wallpaperSpectrumEnabled = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Enable the audio spectrum visualizer over the wallpaper.";
        };
        atmosphereTuning = lib.mkOption {
          type = lib.types.submodule {
            options = lib.genAttrs constraints.appearance.atmosphereMode.values (
              mode:
              lib.mkOption {
                type = lib.types.submodule {
                  options = {
                    opacity = lib.mkOption {
                      type = lib.types.numbers.between constraints.appearance.atmosphereOpacity.min constraints.appearance.atmosphereOpacity.max;
                      default = 0.65;
                      description = "Opacity for the ${mode} procedural wallpaper.";
                    };
                    speed = lib.mkOption {
                      type = lib.types.numbers.between constraints.appearance.atmosphereSpeed.min constraints.appearance.atmosphereSpeed.max;
                      default = 1.0;
                      description = "Animation speed for the ${mode} procedural wallpaper.";
                    };
                  };
                };
                default = { };
                description = "Opacity and motion for the ${mode} procedural wallpaper.";
              }
            );
          };
          default = { };
          description = "Per-atmosphere visual tuning with Nix defaults and runtime overrides.";
        };
        atmosphereEnabled = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Show a procedural atmosphere over the current wallpaper.";
        };
        atmosphereMode = lib.mkOption {
          type = lib.types.enum constraints.appearance.atmosphereMode.values;
          default = "aurora";
          description = "Procedural wallpaper atmosphere style.";
        };
        atmosphereAudioEnabled = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Modulate the wallpaper atmosphere with shared audio analysis.";
        };
        atmosphereReactive = lib.mkOption {
          type = lib.types.submodule {
            options = {
              sensitivity = lib.mkOption {
                type = lib.types.numbers.between constraints.appearance.musicReactiveSensitivity.min constraints.appearance.musicReactiveSensitivity.max;
                default = 1.0;
                description = "Sensitivity of the wallpaper atmosphere audio response.";
              };
              attack = lib.mkOption {
                type = lib.types.numbers.between constraints.appearance.musicReactiveAttack.min constraints.appearance.musicReactiveAttack.max;
                default = 1.0;
                description = "Multiplier for how strongly wallpaper beat transients respond.";
              };
              release = lib.mkOption {
                type = lib.types.numbers.between constraints.appearance.musicReactiveRelease.min constraints.appearance.musicReactiveRelease.max;
                default = 1.0;
                description = "Speed of the wallpaper reactive beat-pulse release.";
              };
              smoothing = lib.mkOption {
                type = lib.types.numbers.between constraints.appearance.musicReactiveSmoothing.min constraints.appearance.musicReactiveSmoothing.max;
                default = 0.0;
                description = "Smoothing coefficient for the wallpaper reactive envelope; zero preserves direct response.";
              };
              emphasis = lib.mkOption {
                type = lib.types.enum constraints.appearance.musicReactiveEmphasis.values;
                default = "balanced";
                description = "Frequency region emphasized by the wallpaper audio response.";
              };
            };
          };
          default = { };
          description = "Wallpaper audio-response settings, independent of reactive shell tint.";
        };
        atmosphereBackdrop = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Use the theme background instead of the underlying wallpaper for the procedural atmosphere.";
        };
        wallpaperResizeMode = lib.mkOption {
          type = lib.types.enum constraints.appearance.wallpaperResizeMode.values;
          default = "crop";
          description = "Scale selected wallpaper images to fit within the display or crop them to fill it.";
        };
        wallpaperTargetOutput = lib.mkOption {
          type = lib.types.str;
          default = "all";
          description = "Display name for wallpaper selections. Empty uses the active display; \\\"all\\\" targets every display.";
        };
        musicReactiveEnabled = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Tint desktop shell surfaces in response to the currently playing audio.";
        };
        musicReactiveSensitivity = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.musicReactiveSensitivity.min constraints.appearance.musicReactiveSensitivity.max;
          default = 1.0;
          description = "Sensitivity of the audio-reactive shell tint.";
        };
        musicReactiveAttack = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.musicReactiveAttack.min constraints.appearance.musicReactiveAttack.max;
          default = 1.0;
          description = "Multiplier for how strongly beat transients respond.";
        };
        musicReactiveRelease = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.musicReactiveRelease.min constraints.appearance.musicReactiveRelease.max;
          default = 1.0;
          description = "Speed of the reactive beat-pulse release.";
        };
        musicReactiveSmoothing = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.musicReactiveSmoothing.min constraints.appearance.musicReactiveSmoothing.max;
          default = 0.0;
          description = "Smoothing coefficient for the sustained reactive envelope; zero preserves direct response.";
        };
        musicReactiveIntensity = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.musicReactiveIntensity.min constraints.appearance.musicReactiveIntensity.max;
          default = 1.0;
          description = "Intensity of the music-reactive shell tint.";
        };
        musicReactiveEmphasis = lib.mkOption {
          type = lib.types.enum constraints.appearance.musicReactiveEmphasis.values;
          default = "balanced";
          description = "Frequency region emphasized by the reactive visual response.";
        };
        spectrumSensitivity = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.spectrumSensitivity.min constraints.appearance.spectrumSensitivity.max;
          default = 1.0;
          description = "Spectrum amplitude.";
        };
        spectrumAttack = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.spectrumAttack.min constraints.appearance.spectrumAttack.max;
          default = 1.0;
          description = "Rise speed of visualizer bands.";
        };
        spectrumRelease = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.spectrumRelease.min constraints.appearance.spectrumRelease.max;
          default = 1.0;
          description = "Fall speed of visualizer bands.";
        };
        spectrumDensity = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.spectrumDensity.min constraints.appearance.spectrumDensity.max;
          default = 1.0;
          description = "Spectrum density multiplier.";
        };
        spectrumOpacity = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.spectrumOpacity.min constraints.appearance.spectrumOpacity.max;
          default = 1.0;
          description = "Spectrum opacity multiplier, capped at 100%.";
        };

        interfaceSpacingPx = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.interfaceSpacingPx.min constraints.appearance.interfaceSpacingPx.max;
          default = 4;
          description = "Base gap between controls in logical pixels, independent of text and pointer target sizes.";
        };
        barIslandHeight = lib.mkOption {
          type = lib.types.ints.between constraints.appearance.barIslandHeight.min constraints.appearance.barIslandHeight.max;
          default = 50;
          description = "Height of the desktop bar islands in logical pixels.";
        };
        frameThickness = lib.mkOption {
          type = lib.types.ints.between constraints.appearance.frameThickness.min constraints.appearance.frameThickness.max;
          default = 26;
          description = "Desktop frame thickness in logical pixels.";
        };
        barVisible = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Show the desktop island bar.";
        };
        frameVisible = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Show the desktop frame around the display.";
        };
        windowTransparencyEnabled = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Use the configured opacity for active and inactive application windows.";
        };
        shellGlassEnabled = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Use translucent shell surfaces with compositor backdrop blur.";
        };
        windowOpacity = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.windowOpacity.min constraints.appearance.windowOpacity.max;
          default = 0.82;
          description = "Opacity of application windows when transparency is enabled, from 0.2 to 1.0 inclusive.";
        };
        glassOpacity = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.glassOpacity.min constraints.appearance.glassOpacity.max;
          default = 0.70;
          description = "Opacity of translucent shell surfaces, from 0.2 to 1.0 inclusive.";
        };
        screenEffectsEnabled = lib.mkOption {
          type = lib.types.submodule {
            options = lib.genAttrs constraints.appearance.screenEffectsEnabled.keys (
              effect:
              lib.mkOption {
                type = lib.types.bool;
                default = false;
                description = "Enable the ${effect} fullscreen effect.";
              }
            );
          };
          default = { };
          description = "Independently enabled fullscreen effects.";
        };
        screenEffectTuning = lib.mkOption {
          type = lib.types.submodule {
            options =
              lib.genAttrs
                [
                  "crt"
                  "glitch"
                  "monochrome"
                  "comfort"
                ]
                (
                  mode:
                  lib.mkOption {
                    type = lib.types.submodule {
                      options = lib.mapAttrs (
                        parameter: bounds:
                        lib.mkOption {
                          type = lib.types.numbers.between bounds.min bounds.max;
                          default =
                            if mode == "monochrome" then
                              lib.getAttr parameter {
                                intensity = 1.0;
                                shape = 0.0;
                                color = 0.0;
                                texture = 0.0;
                                lines = 0.0;
                                speed = 1.0;
                                artifacts = 0.0;
                              }
                            else if mode == "glitch" && parameter == "intensity" then
                              0.25
                            else if mode == "glitch" && parameter == "shape" then
                              0.1
                            else if parameter == "intensity" then
                              0.6
                            else if parameter == "speed" then
                              1.0
                            else if parameter == "artifacts" then
                              0.2
                            else
                              0.5;
                          description = "Tuning parameter for the ${mode} screen effect.";
                        }
                      ) constraints.appearance.screenEffectTuning;
                    };
                    default = { };
                    description = "Independent ${mode} screen effect parameters.";
                  }
                )
              // (lib.mapAttrs (
                mode: parameters:
                lib.mkOption {
                  type = lib.types.submodule {
                    options = lib.mapAttrs (
                      parameter: bounds:
                      lib.mkOption {
                        type = lib.types.numbers.between bounds.min bounds.max;
                        default = lib.getAttr parameter {
                          strength = 1.9;
                          sensitivity = 1.85;
                          minimumBass = 0.65;
                          decay = 0.11;
                          exposure = 0.55;
                        };
                        description = "Tuning parameter for the ${mode} screen effect.";
                      }
                    ) parameters;
                  };
                  default = { };
                  description = "Independent ${mode} screen effect parameters.";
                }
              ) constraints.appearance.screenFxTuning);
          };
          default = { };
          description = "Per-effect fullscreen post-processing tuning.";
        };
        vhsIntensity = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.vhsIntensity.min constraints.appearance.vhsIntensity.max;
          default = 0.72;
          description = "Strength of the VHS tape effect.";
        };
        vhsTracking = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.vhsTracking.min constraints.appearance.vhsTracking.max;
          default = 0.08;
          description = "Amount of rolling tracking distortion in the VHS effect.";
        };
        vhsChroma = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.vhsChroma.min constraints.appearance.vhsChroma.max;
          default = 0.51;
          description = "Strength of red-blue colour separation in the VHS effect.";
        };
        vhsNoise = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.vhsNoise.min constraints.appearance.vhsNoise.max;
          default = 0.32;
          description = "Strength of moving tape grain and luminance flicker.";
        };
        vhsScanlines = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.vhsScanlines.min constraints.appearance.vhsScanlines.max;
          default = 0.0;
          description = "Strength of VHS scanline darkening.";
        };
        vhsDropouts = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.vhsDropouts.min constraints.appearance.vhsDropouts.max;
          default = 0.07;
          description = "Strength of irregular horizontal black tape dropouts.";
        };
        vhsSpeed = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.vhsSpeed.min constraints.appearance.vhsSpeed.max;
          default = 1.0;
          description = "Playback speed multiplier for animated VHS distortion.";
        };
        mediaVisualizerEnabled = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Show the spectrum in Now Playing.";
        };
        mediaVisualizerMode = lib.mkOption {
          type = lib.types.enum constraints.appearance.mediaVisualizerMode.values;
          default = "bars";
          description = "Spectrum presentation for Now Playing: bars or curve.";
        };
        wallpaperVisualizerMode = lib.mkOption {
          type = lib.types.enum constraints.appearance.mediaVisualizerMode.values;
          default = "bars";
          description = "Spectrum presentation for the wallpaper: bars or curve.";
        };
        islandVisualizerEnabled = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Show the spectrum in media island.";
        };
        islandVisualizerMode = lib.mkOption {
          type = lib.types.enum constraints.appearance.mediaVisualizerMode.values;
          default = "bars";
          description = "Spectrum presentation for the ambient media island: bars or curve.";
        };
        controlsVisualizerEnabled = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Show the spectrum in Controls media.";
        };
        controlsVisualizerMode = lib.mkOption {
          type = lib.types.enum constraints.appearance.mediaVisualizerMode.values;
          default = "bars";
          description = "Spectrum presentation for Controls media: bars or curve.";
        };
        wallpaperLyricsEnabled = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Show automatically synchronized lyrics on the wallpaper.";
        };
        lyricsOnlineEnabled = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Find matching timed lyrics using track metadata when no local or cached result exists.";
        };
        lyricsHighlightMode = lib.mkOption {
          type = lib.types.enum constraints.appearance.lyricsHighlightMode.values;
          default = "word";
          description = "Highlight actual word timings where available, whole lines, or nothing.";
        };
        lyricsHighlightColor = lib.mkOption {
          type = lib.types.submodule {
            options = {
              mode = lib.mkOption {
                type = lib.types.enum constraints.appearance.lyricsHighlightColorMode.values;
                default = "theme";
                description = "Resolve completed lyric text from theme neutrals, the primary theme accent, or a chosen colour.";
              };
              custom = lib.mkOption {
                type = lib.types.strMatching "#[0-9A-Fa-f]{6}";
                default = "#86DEC5";
                description = "Selected RGB colour when the lyric highlight colour mode is custom.";
              };
            };
          };
          default = { };
          description = "Lyric-only highlight colour preference, independent of the semantic media role.";
        };
        lyricsWordMovement = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.lyricsWordMovement.min constraints.appearance.lyricsWordMovement.max;
          default = 2.0;
          description = "Multiplier for word lift while timed words are sung; zero disables lift.";
        };
        lyricsFontScale = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.lyricsFontScale.min constraints.appearance.lyricsFontScale.max;
          default = 1.8;
          description = "Relative lyric font size, shared by wallpaper and Now Playing.";
        };
        lyricsLineSpacing = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.lyricsLineSpacing.min constraints.appearance.lyricsLineSpacing.max;
          default = 1.65;
          description = "Minimum line-height multiplier for synchronized lyrics.";
        };
        lyricsContextLines = lib.mkOption {
          type = lib.types.ints.between constraints.appearance.lyricsContextLines.min constraints.appearance.lyricsContextLines.max;
          default = 2;
          description = "Number of preceding and following lyrics visible around the active line.";
        };
        lyricsWidth = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.lyricsWidth.min constraints.appearance.lyricsWidth.max;
          default = 0.84;
          description = "Fraction of the output width occupied by wallpaper lyrics.";
        };
        lyricsHeight = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.lyricsHeight.min constraints.appearance.lyricsHeight.max;
          default = 0.42;
          description = "Maximum fraction of the output height occupied by wallpaper lyrics.";
        };
        lyricsPosition = lib.mkOption {
          type = lib.types.enum constraints.appearance.lyricsPosition.values;
          default = "center";
          description = "Vertical placement of wallpaper lyrics.";
        };
        lyricsAlignment = lib.mkOption {
          type = lib.types.enum constraints.appearance.lyricsAlignment.values;
          default = "center";
          description = "Horizontal alignment of lyric text.";
        };
        lyricsBackdropOpacity = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.lyricsBackdropOpacity.min constraints.appearance.lyricsBackdropOpacity.max;
          default = 0.0;
          description = "Opacity of the theme-derived wallpaper lyric readability scrim.";
        };
        lyricsShadowOpacity = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.lyricsShadowOpacity.min constraints.appearance.lyricsShadowOpacity.max;
          default = 0.46;
          description = "Opacity of the theme-coloured drop shadow behind lyric text.";
        };
        lyricsShadowBlur = lib.mkOption {
          type = lib.types.numbers.between constraints.appearance.lyricsShadowBlur.min constraints.appearance.lyricsShadowBlur.max;
          default = 0.85;
          description = "Softness of the drop shadow behind lyric text.";
        };
        lyricsShowTranslation = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Display source-provided lyric translations when available.";
        };
        lyricsShowRomanization = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Display source-provided romanization when available.";
        };
        lyricsShowBackgroundVocals = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Display independently timed background vocals when provided.";
        };
        lyricsDuetLayout = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Separate duet singer lines by voice lane when the source identifies them.";
        };
        lyricsPreferredRecords = lib.mkOption {
          type = lib.types.attrsOf (lib.types.ints.between 1 2147483647);
          default = { };
          description = "Optional LRCLIB record selections keyed by recording identity.";
        };
        lyricsTimingOffsetMs = lib.mkOption {
          type = lib.types.ints.between constraints.appearance.lyricsTimingOffsetMs.min constraints.appearance.lyricsTimingOffsetMs.max;
          default = 0;
          description = "Adjust lyric timing relative to the MPRIS playback clock in milliseconds.";
        };
        lyricsTrackOffsets = lib.mkOption {
          type = lib.types.attrsOf (
            lib.types.ints.between constraints.appearance.lyricsTimingOffsetMs.min constraints.appearance.lyricsTimingOffsetMs.max
          );
          default = { };
          description = "Optional synchronized-lyrics timing corrections keyed by recording identity.";
        };
        mediaLyricsVisible = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Show synchronized lyrics in Now Playing.";
        };
        mediaPreferredPlayer = lib.mkOption {
          type = lib.types.str;
          default = "";
          description = "Preferred MPRIS desktop entry or stable application identity; empty selects automatically.";
        };
        mediaSeekSeconds = lib.mkOption {
          type = lib.types.ints.between constraints.appearance.mediaSeekSeconds.min constraints.appearance.mediaSeekSeconds.max;
          default = 10;
          description = "Number of seconds to move forward or backward with the media seek actions.";
        };
      };
    };
    default = { };
    description = "Desktop appearance defaults. Saved preferences take precedence until reset.";
  };

  options.my.desktop.hyprland.shell.wallpaperRotation = lib.mkOption {
    type = lib.types.submodule {
      options = {
        mode = lib.mkOption {
          type = lib.types.enum constraints.wallpaperRotation.mode.values;
          default = "off";
          description = "Wallpaper rotation mode.";
        };
        target = lib.mkOption {
          type = lib.types.str;
          default = "all";
          description = "Display target for rotated wallpapers; \"all\" targets every display.";
        };
        intervalMinutes = lib.mkOption {
          type = lib.types.ints.between constraints.wallpaperRotation.intervalMinutes.min constraints.wallpaperRotation.intervalMinutes.max;
          default = 60;
          description = "Minutes between scheduled wallpaper changes.";
        };
        favoritesOnly = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Rotate only wallpapers marked as favourites.";
        };
        collection = lib.mkOption {
          type = lib.types.str;
          default = "";
          description = "Wallpaper collection name to draw from; empty uses the full library.";
        };
        dayStart = lib.mkOption {
          type = lib.types.ints.between constraints.wallpaperRotation.dayStart.min constraints.wallpaperRotation.dayStart.max;
          default = 420;
          description = "Local minute of day when the daytime wallpaper becomes active.";
        };
        nightStart = lib.mkOption {
          type = lib.types.ints.between constraints.wallpaperRotation.nightStart.min constraints.wallpaperRotation.nightStart.max;
          default = 1140;
          description = "Local minute of day when the nighttime wallpaper becomes active.";
        };
        dayWallpaper = lib.mkOption {
          type = lib.types.str;
          default = "";
          description = "Daytime wallpaper path or name; empty disables a separate daytime wallpaper.";
        };
        nightWallpaper = lib.mkOption {
          type = lib.types.str;
          default = "";
          description = "Nighttime wallpaper path or name; empty disables a separate nighttime wallpaper.";
        };
      };
    };
    default = { };
    description = "Wallpaper rotation schedule. Paths and collections are relative to the wallpaper library.";
  };

  options.my.desktop.hyprland.shell.captureLocations = lib.mkOption {
    type = lib.types.submodule {
      options = {
        screenshots = lib.mkOption {
          type = lib.types.str;
          default = "";
          description = "Absolute screenshot directory; empty uses the XDG Pictures directory.";
        };
        recordings = lib.mkOption {
          type = lib.types.str;
          default = "";
          description = "Recording directory. Leave empty to use the recorder default.";
        };
      };
    };
    default = { };
    description = "Default screenshot and recording destinations.";
  };

  options.my.desktop.hyprland.shell.captureFreezeEnabled = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Default frozen screenshot capture mode.";
  };

  options.my.desktop.hyprland.shell.captureEncoding = lib.mkOption {
    type = lib.types.submodule {
      options = {
        imageFormat = lib.mkOption {
          type = lib.types.enum constraints.captureEncoding.imageFormat.values;
          default = "png";
          description = "Default screenshot image format.";
        };
        jpegQuality = lib.mkOption {
          type = lib.types.enum constraints.captureEncoding.jpegQuality.values;
          default = 95;
          description = "JPEG quality for screenshots when imageFormat is jpeg.";
        };
        cursor = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Include the pointer cursor in captures by default.";
        };
        videoFormat = lib.mkOption {
          type = lib.types.enum constraints.captureEncoding.videoFormat.values;
          default = "mp4";
          description = "Default screen recording container format.";
        };
        codec = lib.mkOption {
          type = lib.types.enum constraints.captureEncoding.codec.values;
          default = "libx264";
          description = "Default screen recording video codec.";
        };
        frameRate = lib.mkOption {
          type = lib.types.enum constraints.captureEncoding.frameRate.values;
          default = 0;
          description = "Default recording frame rate; zero selects automatic frame rate.";
        };
        videoQuality = lib.mkOption {
          type = lib.types.enum constraints.captureEncoding.videoQuality.values;
          default = 23;
          description = "Default recording quality parameter.";
        };
        countdown = lib.mkOption {
          type = lib.types.enum constraints.captureEncoding.countdown.values;
          default = 0;
          description = "Default countdown in seconds before recording starts.";
        };
        audio = lib.mkOption {
          type = lib.types.enum constraints.captureEncoding.audio.values;
          default = "none";
          description = "Default audio source for screen recordings.";
        };
      };
    };
    default = { };
    description = "Capture encoding and recording defaults; user capture preferences override individual fields.";
  };

  options.my.desktop.hyprland.shell.notificationApplications = lib.mkOption {
    type = lib.types.attrsOf (
      lib.types.submodule {
        options = {
          popups = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = "Allow application popups.";
          };
          history = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = "Retain application notification history.";
          };
          silent = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Suppress application popups.";
          };
          criticalOnly = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Show only critical popups.";
          };
          privatePreview = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Conceal notification content in popups.";
          };
        };
      }
    );
    default = { };
    description = "Application notification defaults keyed by desktop:<desktop-entry> or name:<application-name>, in lowercase.";
  };

  options.my.desktop.hyprland.shell.notificationsSilent = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = "Default quiet notifications mode.";
  };

  options.my.desktop.hyprland.shell.notificationQuietHours = lib.mkOption {
    type = lib.types.submodule {
      options = {
        enabled = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable scheduled quiet hours for ordinary notification popups.";
        };
        startMinute = lib.mkOption {
          type = lib.types.ints.between constraints.notificationQuietHours.startMinute.min constraints.notificationQuietHours.startMinute.max;
          default = 1320;
          description = "Local minute of day when quiet hours start.";
        };
        endMinute = lib.mkOption {
          type = lib.types.ints.between constraints.notificationQuietHours.endMinute.min constraints.notificationQuietHours.endMinute.max;
          default = 420;
          description = "Local minute of day when quiet hours end.";
        };
        days = lib.mkOption {
          type = lib.types.ints.between constraints.notificationQuietHours.days.min constraints.notificationQuietHours.days.max;
          default = 127;
          description = "Quiet-hour start-day mask, Sunday in bit zero.";
        };
      };
    };
    default = { };
    description = "Default notification quiet hours and days.";
  };

  options.my.desktop.hyprland.shell.notificationsPresentation = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = "Default notification presentation mode (hide popups, retain Activity history).";
  };

  options.my.desktop.hyprland.shell.notificationsHistoryEnabled = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Default notification history retention preference.";
  };

  options.my.desktop.hyprland.shell.nightLight = lib.mkOption {
    type = lib.types.submodule {
      options = {
        mode = lib.mkOption {
          type = lib.types.enum constraints.nightLight.mode.values;
          default = "off";
          description = "Default Night Light operating mode.";
        };
        temperature = lib.mkOption {
          type = lib.types.ints.between constraints.nightLight.temperature.min constraints.nightLight.temperature.max;
          default = 4500;
          description = "Target colour temperature in Kelvin.";
        };
        startMinute = lib.mkOption {
          type = lib.types.ints.between constraints.nightLight.startMinute.min constraints.nightLight.startMinute.max;
          default = 1140;
          description = "Local start minute for custom Night Light.";
        };
        endMinute = lib.mkOption {
          type = lib.types.ints.between constraints.nightLight.endMinute.min constraints.nightLight.endMinute.max;
          default = 420;
          description = "Local end minute for custom Night Light.";
        };
        days = lib.mkOption {
          type = lib.types.ints.between constraints.nightLight.days.min constraints.nightLight.days.max;
          default = 127;
          description = "Custom schedule start-day mask, Sunday in bit zero.";
        };
        transitionMinutes = lib.mkOption {
          type = lib.types.ints.between constraints.nightLight.transitionMinutes.min constraints.nightLight.transitionMinutes.max;
          default = 15;
          description = "Duration of gradual colour-temperature transitions.";
        };
        latitude = lib.mkOption {
          type = lib.types.nullOr (lib.types.numbers.between (-90.0) 90.0);
          default = null;
          description = "Explicit solar latitude; null disables solar mode.";
        };
        longitude = lib.mkOption {
          type = lib.types.nullOr (lib.types.numbers.between (-180.0) 180.0);
          default = null;
          description = "Explicit solar longitude; null disables solar mode.";
        };
      };
    };
    default = { };
    description = "Night Light defaults.";
  };

  options.my.desktop.hyprland.shell.weatherUnits = lib.mkOption {
    type = lib.types.enum constraints.weather.units.values;
    default = "metric";
    description = "Default weather units.";
  };

  options.my.desktop.hyprland.shell.weatherLocation = lib.mkOption {
    type = lib.types.str;
    default = "";
    description = "Optional weather city or latitude,longitude. Empty uses IP-based approximate lookup.";
  };

  options.my.desktop.hyprland.shell.animationsEnabled = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Enable motion and animated transitions in the Hyprland desktop shell.";
  };

  options.my.desktop.hyprland.shell.shellMotionSpeed = lib.mkOption {
    type = lib.types.numbers.between constraints.motion.durationMultiplier.min constraints.motion.durationMultiplier.max;
    default = 1.0;
    description = "Duration multiplier for shell transitions.";
  };

  options.my.desktop.hyprland.shell.adjustmentSteps = lib.mkOption {
    type = lib.types.submodule {
      options = {
        volumePercent = lib.mkOption {
          type = lib.types.ints.between 1 100;
          default = 5;
          description = "Audio gain adjustment in percentage points for desktop shortcuts and wheel input.";
        };
        brightnessPercent = lib.mkOption {
          type = lib.types.ints.between 1 100;
          default = 5;
          description = "Display brightness adjustment in percentage points for desktop shortcuts.";
        };
      };
    };
    default = { };
    description = "Relative desktop audio and brightness adjustment increments.";
  };

  options.my.desktop.hyprland.shell.resourceSampling = lib.mkOption {
    type = lib.types.submodule {
      options = {
        intervalSeconds = lib.mkOption {
          type = lib.types.ints.between constraints.resourceSampling.intervalSeconds.min constraints.resourceSampling.intervalSeconds.max;
          default = 2;
          description = "Seconds between resource dashboard samples.";
        };
        historyLength = lib.mkOption {
          type = lib.types.ints.between constraints.resourceSampling.historyLength.min constraints.resourceSampling.historyLength.max;
          default = 30;
          description = "Number of resource dashboard samples retained.";
        };
      };
    };
    default = { };
    description = "Visible resource dashboard sampling interval and bounded history length.";
  };

  options.my.desktop.hyprland.shell.restoreWindowsOnExit = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = "Default to restoring windows after logout, reboot or poweroff from the desktop session panel.";
  };

  options.my.desktop.hyprland.shell.textScale = lib.mkOption {
    type = lib.types.numbers.between constraints.appearance.textScale.min constraints.appearance.textScale.max;
    default = 1.0;
    description = "Scale text in the Hyprland desktop shell.";
  };

  options.my.desktop.hyprland.shell.videoWallpaper = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    description = "Absolute path to a video wallpaper, played by mpvpaper over the Stylix background.";
  };

  integrations = import ./integrations;

  services.blueman.enable = lib.mkDefault config.hardware.bluetooth.enable;

  assertions = [
    {
      assertion = videoWallpaper == null || lib.hasPrefix "/" videoWallpaper;
      message = "desktop.hyprland.shell.videoWallpaper must be an absolute path";
    }
  ];

  home =
    {
      config,
      osConfig,
      pkgs,
      ...
    }:
    let
      paletteIntegrations = import ./integrations/palette.nix {
        inherit lib pkgs;
        scopes = osConfig.my.resolvedScopes.desktop.hyprland.shell.integrations;
      };
      shellRoot = pkgs.runCommand "desktop-shell-qml" { } ''
        mkdir -p "$out/qml" "$out/integrations"
        cp -r ${./qml}/. "$out/qml/"
        ${lib.concatMapStringsSep "\n" (entry: ''
          mkdir -p "$out/${builtins.dirOf entry.source}"
          test ! -e "$out/${entry.source}"
          cp ${entry.view} "$out/${entry.source}"
          ${lib.concatMapStringsSep "\n" (file: ''
            test ! -e "$out/${builtins.dirOf entry.source}/${builtins.baseNameOf file}"
            cp ${file} "$out/${builtins.dirOf entry.source}/${builtins.baseNameOf file}"
          '') (entry.extraQml or [ ])}
        '') paletteIntegrations}
      '';
      shellPath = "${shellRoot}/qml";
      mediaPlayerWindow = pkgs.writeShellApplication {
        name = "desktop-shell-media-player-window";
        runtimeInputs = [
          pkgs.gnused
          pkgs.jq
          pkgs.systemd
          osConfig.programs.hyprland.package
        ];
        text = builtins.readFile ./scripts/media-player-window.sh;
      };

      lyricsResolver = pkgs.writeShellApplication {
        name = "desktop-shell-lyrics-resolve";
        runtimeInputs = [ (pkgs.python3.withPackages (python: [ python.pyyaml ])) ];
        text = ''
          exec python3 ${./scripts/lyrics-resolve.py} "$@"
        '';
      };

      json = pkgs.formats.json { };

      applyWallpaper = pkgs.writeShellApplication {
        name = "desktop-shell-wallpaper-apply";
        runtimeInputs = [
          wallpaperLibrary
          pkgs.awww
          pkgs.coreutils
          pkgs.gnused
          pkgs.jq
          pkgs.systemd
          pkgs.util-linux
        ];
        text =
          builtins.readFile ./scripts/wallpaper-common.sh + builtins.readFile ./scripts/wallpaper-apply.sh;
      };

      wallpaperLibrary = pkgs.writeShellApplication {
        name = "desktop-shell-wallpaper-library";
        runtimeInputs = [
          pkgs.awww
          pkgs.coreutils
          pkgs.findutils
          pkgs.ffmpeg
          pkgs.jq
          pkgs.systemd
          pkgs.util-linux
        ];
        text =
          builtins.readFile ./scripts/wallpaper-common.sh + builtins.readFile ./scripts/wallpaper-library.sh;
      };

      wallpaperPolicy = pkgs.writeShellApplication {
        name = "desktop-shell-wallpaper-policy";
        runtimeInputs = [
          pkgs.python3
          pkgs.systemd
        ];
        text = ''
          export DESKTOP_WALLPAPER_LIBRARY=${lib.escapeShellArg (lib.getExe wallpaperLibrary)}
          export DESKTOP_WALLPAPER_POLICY_DEFAULTS=${lib.escapeShellArg (builtins.toJSON wallpaperRotation)}
          export DESKTOP_WALLPAPER_POLICY_CONSTRAINTS=${lib.escapeShellArg (builtins.toJSON constraints.wallpaperRotation)}
          exec python3 ${./scripts/wallpaper-policy.py} "$@"
        '';
      };

      wallpaperVideoFromState = pkgs.writeShellApplication {
        name = "desktop-shell-wallpaper-video-from-state";
        runtimeInputs = [
          pkgs.jq
          pkgs.awww
          pkgs.mpvpaper
          pkgs.coreutils
        ];
        text =
          builtins.readFile ./scripts/wallpaper-common.sh
          + builtins.readFile ./scripts/wallpaper-video-from-state.sh;
      };

      # The subscribed iCal URL is a runtime-only secret. Google Calendar
      # publishes a standard VCALENDAR feed; khal already owns local event UI.
      agendaIcalSync = pkgs.writeShellApplication {
        name = "desktop-shell-ical-sync";
        runtimeInputs = [
          pkgs.python3
          pkgs.vdirsyncer
        ];
        text = ''
          exec python3 ${./scripts/ical-sync.py}
        '';
      };

      agendaSetup = pkgs.writeShellApplication {
        name = "desktop-shell-agenda-setup";
        runtimeInputs = [ pkgs.coreutils ];
        text = builtins.readFile ./scripts/agenda-setup.sh;
      };

      agendaQuery = pkgs.writeShellApplication {
        name = "desktop-shell-agenda-query";
        runtimeInputs = [
          pkgs.python3
          pkgs.khal
        ];
        text = ''
          exec python3 ${./scripts/agenda-query.py} "$@"
        '';
      };

      clipboardPreview = pkgs.writeShellApplication {
        name = "desktop-shell-clipboard-preview";
        runtimeInputs = [
          clipboardOperations
          pkgs.cliphist
          pkgs.coreutils
          pkgs.findutils
          pkgs.imagemagick
        ];
        text = builtins.readFile ./scripts/clipboard-preview.sh;
      };

      clipboardOperations = pkgs.writeShellApplication {
        name = "desktop-shell-clipboard-operations";
        runtimeInputs = [
          pkgs.cliphist
          pkgs.python3
          pkgs.wl-clipboard
          pkgs.systemd
        ];
        text = ''
          exec python3 ${./scripts/clipboard-operations.py} "$@"
        '';
      };

      spectrumAnalyzer = pkgs.desktop-shell-spectrum;

      keybindings = (import ../keybindings.nix).bindings {
        terminal = osConfig.my.defaults.terminal;
        browser = osConfig.my.defaults.browser;
      };
      mainModifierLabel = config.wayland.windowManager.hyprland.settings.mainMod._var;
      mehModifierLabel = config.wayland.windowManager.hyprland.settings.mehMod._var;
      launcherSlotBindings = lib.filter (
        binding:
        binding.submap == "launcher"
        && binding.action.type == "global"
        && lib.hasPrefix "desktop-shell:launcher-slot-" binding.action.value
      ) keybindings;
      launcherSlotsHint = "${mainModifierLabel} + ${(builtins.head launcherSlotBindings).key}–${(lib.last launcherSlotBindings).key}";

      navigationKey =
        id:
        let
          binding = lib.findFirst (entry: entry.id == id && entry.submap == null) null keybindings;
        in
        if binding == null then throw "Missing canonical navigation shortcut: ${id}" else binding.key;

      renderShortcut =
        binding:
        let
          modLabel =
            modifier:
            if modifier == "main" then
              mainModifierLabel
            else if modifier == "meh" then
              mehModifierLabel
            else
              lib.toUpper modifier;
          key = if binding.label != null then binding.label else binding.key;
        in
        lib.concatStringsSep " + " ((map modLabel binding.mods) ++ [ key ]);

      cheatsheetBindings = map (binding: {
        key = renderShortcut binding;
        code = binding.key;
        inherit (binding) description section mods;
      }) (lib.filter (binding: binding.cheatsheet) keybindings);

      shortcuts = lib.listToAttrs (
        map (binding: {
          name = binding.id;
          value = renderShortcut binding;
        }) (lib.filter (binding: binding.id != null) keybindings)
      );

      keyboardPython = pkgs.python3.withPackages (ps: [
        ps.keymap-drawer
        ps.json5
      ]);

      builtInKeyboard =
        pkgs.runCommand "desktop-shell-us-ansi" { nativeBuildInputs = [ keyboardPython ]; }
          ''
            python3 ${./scripts/keyboard-profiles.py} --directory "$out" preset us-ansi
          '';

      keyboardProfiles = pkgs.writeShellApplication {
        name = "desktop-shell-keyboards";
        runtimeInputs = [ keyboardPython ];
        text = ''
          export DESKTOP_SHELL_BUILTIN_KEYBOARD=${lib.escapeShellArg "${builtInKeyboard}/us-ansi.json"}
          exec python3 ${./scripts/keyboard-profiles.py} "$@"
        '';
      };

      hyprlandPluginControl = pkgs.writeShellApplication {
        name = "desktop-hyprland-control";
        runtimeInputs = [ pkgs.socat ];
        text = builtins.readFile ./scripts/hyprland-plugin-control.sh;
      };

      vhsControl = pkgs.writeShellApplication {
        name = "desktop-shell-vhs";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.gnused
          pkgs.jq
          pkgs.python3
          pkgs.glslang
          pkgs.util-linux
          hyprlandPluginControl
          osConfig.programs.hyprland.package
        ];
        text = ''
          export DESKTOP_VHS_DEFAULTS=${lib.escapeShellArg (builtins.toJSON appearance)}
          export DESKTOP_VHS_CONSTRAINTS=${lib.escapeShellArg (builtins.toJSON constraints.appearance)}
          export SCREEN_COMPOSITOR_GENERATOR=${lib.escapeShellArg "${./scripts/compose-screen-effects.py}"}
          export SCREEN_VHS_SOURCE=${lib.escapeShellArg "${./shaders/vhs.frag}"}
          export SCREEN_EFFECT_DEFAULTS=${lib.escapeShellArg (builtins.toJSON appearance.screenEffectTuning)}
          export SCREEN_EFFECT_CONSTRAINTS=${lib.escapeShellArg (builtins.toJSON constraints.appearance.screenEffectTuning)}
          export SCREEN_CRT_SOURCE=${lib.escapeShellArg "${./shaders/crt.frag}"}
          export SCREEN_GLITCH_SOURCE=${lib.escapeShellArg "${./shaders/glitch.frag}"}
          export SCREEN_MONOCHROME_SOURCE=${lib.escapeShellArg "${./shaders/monochrome.frag}"}
          export SCREEN_COMFORT_SOURCE=${lib.escapeShellArg "${./shaders/comfort.frag}"}
          ${builtins.readFile ./scripts/vhs.sh}
        '';
      };

      atmosphereShader =
        pkgs.runCommand "desktop-shell-atmosphere.qsb"
          {
            nativeBuildInputs = [ pkgs.qt6.qtshadertools ];
          }
          ''
            qsb --glsl "100 es,120,150,300 es" -o "$out" ${./shaders/atmosphere.frag}
          '';

      workspaceLayouts = pkgs.writeShellApplication {
        name = "desktop-shell-workspace-layouts";
        runtimeInputs = [
          pkgs.python3
          osConfig.programs.hyprland.package
        ];
        text = ''
          exec python3 ${./scripts/workspace-layouts.py} "$@"
        '';
      };

      windowRules = pkgs.writeShellApplication {
        name = "desktop-shell-window-rules";
        runtimeInputs = [
          pkgs.python3
          osConfig.programs.hyprland.package
        ];
        text = ''exec python3 ${./scripts/window-rules.py} "$@"'';
      };

      runtimeConfig = json.generate "desktop-shell-runtime.json" {
        constraints = constraints // {
          appearance = constraints.appearance // {
            # Keep the native compositor baseline representable in the UI.
            blurSize = {
              integer = true;
              min = lib.min 5 config.wayland.windowManager.hyprland.settings.config.decoration.blur.size;
              max = lib.max 25 config.wayland.windowManager.hyprland.settings.config.decoration.blur.size;
            };
          };
        };
        wallpaperVideoDefault = videoWallpaper;
        inputDefaults = {
          inherit (config.wayland.windowManager.hyprland.settings.config) input;
          gestures = config.wayland.windowManager.hyprland.settings.config.gestures or { };
        };
        defaults = {
          terminal = osConfig.my.defaults.terminal;
          editor = osConfig.my.defaults.editor;
        };

        accessibility.textScale = textScale;
        motion.animationsEnabled = animationsEnabled;
        motion.durationMultiplier = shellMotionSpeed;
        inherit
          adjustmentSteps
          resourceSampling
          nightLight
          wallpaperRotation
          ;
        session.restoreWindowsOnExit = restoreWindowsOnExit;
        palette = {
          inherit quicklinks;
          inherit snippets;
          fileRoots = fileSearchRoots;
          integrations = map (
            entry:
            (builtins.removeAttrs entry [
              "view"
              "extraQml"
              "source"
            ])
            // {
              view = "${shellRoot}/${entry.source}";
            }
          ) paletteIntegrations;
        };
        # Compositor blur is declared by Hyprland itself. The shell only
        # receives evaluated defaults for its transient/persistent user overrides.
        appearance = appearance // {
          inherit textScale;
          blurEnabled = config.wayland.windowManager.hyprland.settings.config.decoration.blur.enabled;
          blurSize = config.wayland.windowManager.hyprland.settings.config.decoration.blur.size;
        };
        capture.freezeEnabled = captureFreezeEnabled;
        capture.encoding = captureEncoding;
        notifications = {
          silent = notificationsSilent;
          presentation = notificationsPresentation;
          historyEnabled = notificationsHistoryEnabled;
          quietHours = notificationQuietHours;
          applications = notificationApplications;
        };
        weather.location = weatherLocation;
        weather.units = weatherUnits;
        keybindings = cheatsheetBindings;
        shortcutHints = {
          launcherSlots = launcherSlotsHint;
          hubPrevious = navigationKey "workspace.previous";
          hubNext = navigationKey "workspace.next";
          statusInspect = navigationKey "status.inspect";
          microphoneMute = navigationKey "audio.microphoneMute";
          passthruExit =
            let
              binding = lib.findFirst (
                entry: entry.id == "keyboard.passthruExit" && entry.submap == "passthru"
              ) null keybindings;
            in
            if binding == null then
              throw "Missing canonical passthrough exit shortcut"
            else
              renderShortcut binding;
        };
        inherit shortcuts;
        shellBindings = import ./keybindings.nix;

        tools = {
          atmosphereShader = "${atmosphereShader}";
          pwMetadata = lib.getExe' pkgs.pipewire "pw-metadata";
          pwDump = lib.getExe' pkgs.pipewire "pw-dump";
          wpctl = lib.getExe' pkgs.wireplumber "wpctl";
          timeout = lib.getExe' pkgs.coreutils "timeout";
          busctl = lib.getExe' pkgs.systemd "busctl";
          mediaPlayerWindow = lib.getExe mediaPlayerWindow;
          lyricsResolver = lib.getExe lyricsResolver;
          weatherCurl = lib.getExe pkgs.curl;
          agendaQuery = lib.getExe agendaQuery;
          agendaSetup = lib.getExe agendaSetup;
          brightnessctl = lib.getExe pkgs.brightnessctl;
          cliphist = lib.getExe pkgs.cliphist;
          emojiTest = "${pkgs.unicode-emoji}/share/unicode/emoji/emoji-test.txt";
          resourceProbe = lib.getExe resourceProbe;
          resourceProcess = lib.getExe resourceProcess;
          keyboardPreset = "${builtInKeyboard}/us-ansi.json";
          inputSettings = lib.getExe inputSettings;
          portalPermissions = lib.getExe portalPermissions;
          findmnt = lib.getExe' pkgs.util-linux "findmnt";
          df = lib.getExe' pkgs.coreutils "df";
          copyText = lib.getExe' pkgs.wl-clipboard "wl-copy";
          clipboardPreview = lib.getExe clipboardPreview;
          clipboardOperations = lib.getExe clipboardOperations;
          lockSession = lib.getExe lockCommand;
          networkConnectionEditor = lib.getExe' pkgs.networkmanagerapplet "nm-connection-editor";
          nmcli = lib.getExe' pkgs.networkmanager "nmcli";
          hyprctl = lib.getExe' osConfig.programs.hyprland.package "hyprctl";
          workspaceLayouts = lib.getExe workspaceLayouts;
          windowRules = lib.getExe windowRules;
          easyeffects = lib.getExe pkgs.easyeffects;
          easyeffectsCli = lib.getExe (
            pkgs.writeShellApplication {
              name = "desktop-shell-easyeffects-cli";
              runtimeInputs = [ pkgs.easyeffects ];
              text = ''
                export LC_ALL=C
                exec easyeffects "$@"
              '';
            }
          );
          hyprlandPluginControl = lib.getExe hyprlandPluginControl;
          vhsControl = lib.getExe vhsControl;
          sessionCommand = lib.getExe sessionCommand;
          urlOpen = lib.getExe' pkgs.xdg-utils "xdg-open";
          paletteSearch = lib.getExe paletteSearch;
          clipboardPaste = lib.getExe' pkgs.wl-clipboard "wl-paste";
          wallpaperLibrary = lib.getExe wallpaperLibrary;
          wallpaperPolicy = lib.getExe wallpaperPolicy;
          recordingToggle = lib.getExe recordingToggle;
          recordingLibrary = lib.getExe recordingLibrary;
          captureLocations = lib.getExe captureLocationsCommand;
          resetAvailability = lib.getExe resetAvailability;
          frozenCapture = lib.getExe frozenCapture;
          colourPicker = lib.getExe colourPicker;
          nightLightControl = lib.getExe nightLightControl;
          displaySettings = lib.getExe pkgs.nwg-displays;
          displayControl = lib.getExe displayControl;
          displayDdc = lib.getExe displayDdc;
          notifySend = lib.getExe' pkgs.libnotify "notify-send";
        };
      };

      shellEnvironment = ''
        export DESKTOP_SHELL_RUNTIME="''${XDG_CONFIG_HOME:-$HOME/.config}/desktop-shell/runtime.json"
        export QML_IMPORT_PATH="${pkgs.desktop-shell-visuals}/lib/qt-6/qml''${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}"
        ${lib.optionalString (
          config.gtk.iconTheme != null
        ) "export QS_ICON_THEME=${lib.escapeShellArg config.gtk.iconTheme.name}"}
      '';

      launcher = pkgs.writeShellApplication {
        name = "desktop-shell";
        runtimeInputs = [ pkgs.quickshell ];
        text = ''
          ${shellEnvironment}
          exec qs --path "${shellPath}" "$@"
        '';
      };

      lockServiceLauncher = pkgs.writeShellApplication {
        name = "desktop-shell-lock-shell";
        runtimeInputs = [ pkgs.quickshell ];
        text = ''
          ${shellEnvironment}
          exec qs --no-duplicate --path "${shellPath}/lock.qml"
        '';
      };

      lockCommand = pkgs.writeShellApplication {
        name = "desktop-shell-lock";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.systemd
        ];
        text = builtins.readFile ./scripts/lock.sh;
      };

      displayDdc = pkgs.writeShellApplication {
        name = "desktop-shell-display-ddc";
        runtimeInputs = [
          pkgs.ddcutil
          pkgs.python3
          osConfig.programs.hyprland.package
        ];
        text = ''
          exec python3 ${./scripts/display-ddc.py} "$@"
        '';
      };

      displayControl = pkgs.writeShellApplication {
        name = "desktop-shell-display-control";
        runtimeInputs = [
          pkgs.python3
          pkgs.systemd
          osConfig.programs.hyprland.package
        ];
        text = ''
          exec python3 ${./scripts/display-settings.py} "$@"
        '';
      };

      nightLightControl = pkgs.writeShellApplication {
        name = "desktop-shell-night-light";
        runtimeInputs = [
          pkgs.systemd
          pkgs.hyprsunset
          osConfig.programs.hyprland.package
          (pkgs.python3.withPackages (ps: [ ps.astral ]))
        ];
        text = ''
          export DESKTOP_NIGHT_LIGHT_DEFAULTS=${lib.escapeShellArg (builtins.toJSON nightLight)}
          export DESKTOP_NIGHT_LIGHT_CONSTRAINTS=${lib.escapeShellArg (builtins.toJSON constraints.nightLight)}
          exec python3 ${./scripts/night-light.py} "$@"
        '';
      };

      colourPicker = pkgs.writeShellApplication {
        name = "desktop-shell-pick-colour";
        runtimeInputs = [
          pkgs.bash
          pkgs.hyprpicker
          pkgs.wl-clipboard
          pkgs.libnotify
          pkgs.systemd
        ];
        text = builtins.readFile ./scripts/pick-colour.sh;
      };

      resetAvailability = pkgs.writeShellApplication {
        name = "desktop-shell-reset-availability";
        runtimeInputs = [ pkgs.python3 ];
        text = ''
          exec python3 ${./scripts/reset-availability.py}
        '';
      };

      captureLocationsCommand = pkgs.writeShellApplication {
        name = "desktop-shell-capture-locations";
        runtimeInputs = [
          pkgs.python3
          pkgs.systemd
          pkgs.kdePackages.kdialog
        ];
        text = ''
          export DESKTOP_SHELL_SCREENSHOT_DIR=${lib.escapeShellArg captureLocations.screenshots}
          export DESKTOP_SHELL_RECORDING_DIR=${lib.escapeShellArg captureLocations.recordings}
          exec python3 ${./scripts/capture-locations.py} "$@"
        '';
      };

      captureEncodingEnvironment = ''
        export DESKTOP_CAPTURE_DEFAULTS=${lib.escapeShellArg (builtins.toJSON captureEncoding)}
        export DESKTOP_CAPTURE_CONSTRAINTS=${lib.escapeShellArg (builtins.toJSON constraints.captureEncoding)}
        ${builtins.readFile ./scripts/capture-encoding.sh}
      '';

      recordRegion = pkgs.writeShellApplication {
        name = "desktop-shell-record-region";
        runtimeInputs = [
          pkgs.jq
          captureLocationsCommand
          pkgs.coreutils
          pkgs.slurp
          pkgs.wf-recorder
          pkgs.pulseaudio
        ];
        text = captureEncodingEnvironment + builtins.readFile ./scripts/record-region.sh;
      };

      imageMarkup = pkgs.writeShellApplication {
        name = "desktop-shell-markup";
        runtimeInputs = [
          captureLocationsCommand
          pkgs.coreutils
          pkgs.file
          pkgs.kdePackages.kdialog
          pkgs.wl-clipboard
        ];
        text = builtins.readFile ./scripts/markup.sh;
      };

      frozenCapture = pkgs.writeShellApplication {
        name = "desktop-shell-frozen-capture";
        runtimeInputs = [
          pkgs.jq
          captureLocationsCommand
          captureNotify
          imageMarkup
          pkgs.grim
          pkgs.imagemagick
          pkgs.coreutils
          pkgs.wl-clipboard
          pkgs.systemd
          pkgs.tesseract
          pkgs.libnotify
        ];
        text = captureEncodingEnvironment + builtins.readFile ./scripts/frozen-capture.sh;
      };

      recordingToggle = pkgs.writeShellApplication {
        name = "desktop-shell-recording-toggle";
        runtimeInputs = [
          pkgs.jq
          pkgs.systemd
          pkgs.coreutils
        ];
        text = captureEncodingEnvironment + builtins.readFile ./scripts/recording-toggle.sh;
      };

      notificationOpen = pkgs.writeShellApplication {
        name = "desktop-shell-open-capture";
        runtimeInputs = [
          captureLocationsCommand
          imageMarkup
          pkgs.quickshell
          pkgs.xdg-utils
          pkgs.losslesscut
        ];
        text = ''
          export DESKTOP_SHELL_SHELL_PATH=${lib.escapeShellArg "${shellPath}"}
          ${builtins.readFile ./scripts/open-capture.sh}
        '';
      };

      captureNotify = pkgs.writeShellApplication {
        name = "desktop-shell-capture-notify";
        runtimeInputs = [
          notificationOpen
          recordingLibrary
          pkgs.coreutils
          pkgs.libnotify
        ];
        text = builtins.readFile ./scripts/capture-notify.sh;
      };

      recordingLibrary = pkgs.writeShellApplication {
        name = "desktop-shell-recordings";
        runtimeInputs = [
          captureLocationsCommand
          pkgs.tesseract
          pkgs.zbar
          imageMarkup
          pkgs.coreutils
          pkgs.findutils
          pkgs.glib
          pkgs.ffmpeg
          pkgs.jq
          pkgs.gnused
          pkgs.xdg-utils
          pkgs.losslesscut
          pkgs.wl-clipboard
        ];
        text = builtins.readFile ./scripts/recordings.sh;
      };

      recordingFinalize = pkgs.writeShellApplication {
        name = "desktop-shell-recording-finalize";
        runtimeInputs = [
          captureNotify
          pkgs.coreutils
          pkgs.ffmpeg
          pkgs.libnotify
          pkgs.systemd
        ];
        text = builtins.readFile ./scripts/recording-finalize.sh;
      };

      sessionCommand = pkgs.writeShellApplication {
        name = "desktop-shell-session";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.hypr-persist
          pkgs.libnotify
          pkgs.systemd
          pkgs.uwsm
        ];
        text = builtins.readFile ./scripts/session.sh;
      };
    in
    {
      # Hyprland draws and hit-tests lower order values above higher ones.
      # Keep interactive shell surfaces above ordinary overlay clients regardless
      # of map order, while preserving the priority of global modal dialogs.
      wayland.windowManager.hyprland.settings.layer_rule = [
        {
          match.namespace = "^desktop-shell-expansion$";
          order = -10;
        }
        {
          match.namespace = "^desktop-shell-notification-popup$";
          order = -15;
        }
        {
          match.namespace = "^desktop-shell-modal$";
          order = -20;
        }
        {
          match.namespace = "^desktop-shell-capture$";
          order = -30;
        }
        {
          match.namespace = "^desktop-shell-authentication$";
          order = -40;
        }
      ];

      services.awww.enable = true;
      programs.quickshell.enable = true;

      home.packages = [
        keyboardProfiles
        vhsControl
        launcher
        paletteSearch
        resourceProcess
        inputSettings
        lockCommand
        sessionCommand
        clipboardOperations
        wallpaperLibrary
        recordingToggle
        imageMarkup
        workspaceLayouts
        windowRules
        (pkgs.makeDesktopItem {
          name = "desktop-shell-markup";
          desktopName = "Annotate Image";
          genericName = "Screenshot and image markup";
          exec = "${lib.getExe imageMarkup} %f";
          icon = "accessories-text-editor";
          categories = [ "Graphics" ];
          mimeTypes = [
            "image/png"
            "image/jpeg"
            "image/webp"
            "image/bmp"
            "image/gif"
          ];
        })
        colourPicker
        nightLightControl
        agendaIcalSync
        pkgs.mpvpaper
        spectrumAnalyzer
      ];

      # A standalone shell keeps its configuration even without the optional theme scope.
      # The theme policy overrides this default with its Stylix-generated palette.
      xdg.configFile."desktop-shell/theme.json".source = lib.mkDefault (
        json.generate "desktop-shell-fallback-theme.json" {
          theme = {
            background = "#111111";
            surface = "#1a1a1a";
            surfaceRaised = "#242424";
            outline = "#383838";
            textMuted = "#909090";
            text = "#d0d0d0";
            textStrong = "#e5e5e5";
            textBright = "#ffffff";
            critical = "#ef767a";
            warning = "#e9b96e";
            positive = "#8dc59a";
            accent = "#80bce6";
            accentSecondary = "#bca7e8";
            accentTertiary = "#86d2c7";
            accentWarm = "#e9aa80";
            accentWorkspace = "#80bce6";
            accentUtility = "#bca7e8";
            accentEnergy = "#e9b96e";
            accentNature = "#8dc59a";
          };
          roles = {
            command = "#80bce6";
            choice = "#bca7e8";
            adjustment = "#86d2c7";
            readback = "#e9aa80";
            utility = "#bca7e8";
            search = "#e9b96e";
            toggle = "#8dc59a";
            progress = "#86d2c7";
            focus = "#80bce6";
            theme = "#80bce6";
            media = "#bca7e8";
            workspace = "#80bce6";
            attention = "#ef767a";
            display = "#80bce6";
            connectivity = "#86d2c7";
            warmth = "#e9aa80";
            capture = "#e9aa80";
            screenshot = "#80bce6";
            audio = "#bca7e8";
            resources = "#e9b96e";
            power = "#80bce6";
            notifications = "#8dc59a";
            calendar = "#8dc59a";
            wallpaper = "#8dc59a";
            clipboard = "#bca7e8";
            weather = "#e9aa80";
            daylight = "#e9b96e";
            night = "#bca7e8";
            temperature = "#e9aa80";
            wind = "#8dc59a";
            cold = "#80bce6";
            motion = "#bca7e8";
            spectrum = "#bca7e8";
            reactive = "#bca7e8";
            inhibition = "#e9b96e";
            schedule = "#bca7e8";
            precipitation = "#86d2c7";
            positive = "#8dc59a";
            warning = "#e9b96e";
            critical = "#ef767a";
          };
          fonts = {
            sans = "sans-serif";
            serif = "serif";
            mono = "monospace";
          };
          wallpaper = "";
          tools.themeSet = "";
        }
      );

      xdg.configFile."desktop-shell/runtime.json".source = runtimeConfig;

      systemd.user.paths.desktop-shell-wallpaper-image = {
        Unit.Description = "Reload wallpaper when the selected theme changes";
        Unit.PartOf = [ sessionTarget ];
        Path.PathChanged = "%h/.config/desktop-shell/theme.json";
        Install.WantedBy = [ sessionTarget ];
      };

      systemd.user.timers.desktop-shell-ical-sync = {
        Unit.Description = "Refresh the local read-only iCalendar subscription";
        Timer = {
          OnCalendar = "*:0/30";
          RandomizedDelaySec = "90s";
          Persistent = true;
          Unit = "desktop-shell-ical-sync.service";
        };
        Install.WantedBy = [ "timers.target" ];
      };

      systemd.user.timers.desktop-shell-wallpaper-rotation = {
        Unit = {
          Description = "Re-evaluate the active wallpaper rotation policy";
          PartOf = [ sessionTarget ];
        };
        Timer = {
          OnCalendar = "*-*-* *:*:00";
          AccuracySec = "1s";
          Unit = "desktop-shell-wallpaper-rotation.service";
        };
      };

      systemd.user.timers.desktop-shell-display-preview = {
        Unit.Description = "Revert an unconfirmed display layout";
        Timer = {
          OnActiveSec = "20s";
          AccuracySec = "100ms";
          Unit = "desktop-shell-display-preview.service";
        };
      };

      systemd.user.timers.desktop-shell-night-light-apply = {
        Unit = {
          Description = "Re-evaluate Night Light schedules and overrides";
          PartOf = [ sessionTarget ];
        };
        Timer = {
          OnCalendar = "*-*-* *:*:00";
          AccuracySec = "1s";
          Unit = "desktop-shell-night-light-apply.service";
        };
      };

      systemd.user.services = {
        desktop-shell-wallpaper-rotation = {
          Unit = {
            Description = "Apply the active wallpaper rotation policy";
            After = [ "desktop-shell-wallpaper-image.service" ];
            PartOf = [ sessionTarget ];
          };
          Service = {
            Type = "oneshot";
            ExecStart = "${lib.getExe wallpaperPolicy} apply";
          };
          Install.WantedBy = [ sessionTarget ];
        };

        desktop-shell-display-preview = {
          Unit.Description = "Restore the previous display layout";
          Service = {
            Type = "oneshot";
            ExecStart = "${lib.getExe displayControl} rollback";
          };
        };

        desktop-shell-palette-index = {
          Unit = {
            Description = "Watch local files and bookmarks for command palette indexing";
            PartOf = [ sessionTarget ];
          };
          Service = {
            Type = "simple";
            ExecStart = "${lib.getExe paletteSearch} watch";
            Restart = "on-failure";
            RestartSec = "5s";
          };
          Install.WantedBy = [ sessionTarget ];
        };

        desktop-shell-ical-sync = {
          Unit = {
            Description = "Refresh subscribed iCalendar events for khal";
          };
          Service = {
            Type = "oneshot";
            ExecStart = lib.getExe agendaIcalSync;
            # Three feeds can independently exhaust bounded download and sync timeouts.
            TimeoutStartSec = 300;
          };
        };

        desktop-shell-wallpaper-image = {
          Unit = {
            Description = "Apply the Stylix wallpaper with awww transitions";
            Wants = [ "awww.service" ];
            After = [
              "awww.service"
              sessionTarget
            ];
            PartOf = [ sessionTarget ];
          };

          Service = {
            Type = "oneshot";
            ExecStart = lib.getExe applyWallpaper;
            Restart = "on-failure";
            RestartSec = 2;
          };

          Install.WantedBy = [ sessionTarget ];
        };

        "desktop-shell-wallpaper-video@" = {
          Unit = {
            Description = "Selected video wallpaper on %i";
            PartOf = [ sessionTarget ];
            Wants = [ "awww.service" ];
            After = [
              "awww.service"
              sessionTarget
            ];
          };
          Service = {
            ExecStart = "${lib.getExe wallpaperVideoFromState} %i";
            Restart = "on-failure";
            RestartSec = 2;
          };
        };

        desktop-shell-night-light = {
          Unit = {
            Description = "Hyprland colour temperature";
            After = [ sessionTarget ];
            PartOf = [ sessionTarget ];
            # Rapid manual temperature changes must never permanently lock
            # Night Light out with start-limit-hit.
            StartLimitIntervalSec = 0;
          };
          Service = {
            ExecStart = "${lib.getExe nightLightControl} run";
            # Hyprsunset aborts when the Wayland/CTM connection disappears
            # during a compositor reset. Recover while the session remains up;
            # an explicit stop (Night Light off) must still stay stopped.
            Restart = "on-failure";
            RestartSec = 2;
          };
        };

        desktop-shell-night-light-apply = {
          Unit = {
            Description = "Apply Night Light policy and scheduled colour temperature";
            After = [ sessionTarget ];
          };
          Service = {
            Type = "oneshot";
            ExecStart = "${lib.getExe nightLightControl} apply";
          };
          Install.WantedBy = [ sessionTarget ];
        };

        desktop-shell-spectrum = {
          Unit = {
            Description = "Hyprland desktop audio spectrum analyser";
            PartOf = [ sessionTarget ];
            After = [
              sessionTarget
              "pipewire.service"
            ];
            StartLimitIntervalSec = 0;
          };

          Service = {
            ExecStart = lib.getExe spectrumAnalyzer;
            Restart = "on-failure";
            RestartSec = 2;
          };

          Install.WantedBy = [ sessionTarget ];
        };

        desktop-shell-recording = {
          Unit = {
            Description = "Record a selected Wayland screen region";
            PartOf = [ sessionTarget ];
            After = [ sessionTarget ];
          };
          Service = {
            ExecStart = lib.getExe recordRegion;
            UMask = "0077";
            ExecStopPost = lib.getExe recordingFinalize;
            KillSignal = "SIGINT";
            TimeoutStopSec = 15;
            Restart = "no";
          };
        };

        desktop-shell-lock = {
          Unit = {
            Description = "Hyprland desktop session lock";
            PartOf = [ sessionTarget ];
            After = [ sessionTarget ];
            X-SwitchMethod = "keep-old";
          };

          Service = {
            ExecStart = lib.getExe lockServiceLauncher;
            UMask = "0077";
            Restart = "no";
          };
        };

        desktop-shell = {
          Unit = {
            Description = "Hyprland desktop shell";
            # Home Manager replaces both configuration symlinks on theme
            # switches. FileView may keep watching the former store target,
            # so restart when either evaluated source changes.
            X-Restart-Triggers = [
              runtimeConfig
            ]
            ++ lib.optional (
              config.xdg.configFile ? "desktop-shell/theme.json"
            ) config.xdg.configFile."desktop-shell/theme.json".source;
            PartOf = [ sessionTarget ];
            Wants = [ "desktop-shell-spectrum.service" ];
            After = [
              sessionTarget
              "desktop-shell-spectrum.service"
            ];
          };

          Service = {
            ExecStartPre = "${lib.getExe' pkgs.coreutils "touch"} %t/desktop-shell-recording.state";
            ExecStart = "${lib.getExe launcher} --no-duplicate";
            UMask = "0077";
            Restart = "on-failure";
            RestartSec = 1;
          };

          Install.WantedBy = [ sessionTarget ];
        };
      };
    };
}
