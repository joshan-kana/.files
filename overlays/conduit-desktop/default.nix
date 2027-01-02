_:
let
  release = {
    version = "0.3.10";
    hash = "sha256-VfjAiZhmTwSb1DdFXg6cPqI6IXoz0OVj14b/s4wZkGU=";
  };
  debRevision = "1";
  linuxPackages = {
    x86_64-linux = {
      debArch = "amd64";
      hash = "sha256-YvQ5+p8Le6hwn6gUekCXTsWyk94wxG2bYk0zWGMJbLQ=";
    };
  };
  sourcePackages = {
    aarch64-linux = {
      srcHash = "sha256-eSOBVYfmJsE0WhI8uF8fyyJzrLdYNv4al4abhDY3w28=";
      mermaidOwner = "orestesgaolin";
      mermaidRepo = "mermaid";
      mermaidRev = "fd086a904abdc98f4d2761d04c5ec98f07ad85ae";
      mermaidHash = "sha256-idph2EbFf3kJiIkeEOzDQM7LOasoxFiYS0iYGpqkK2w=";
      katexOwner = "orestesgaolin";
      katexRepo = "katex";
      katexRev = "fdb0a3dc2ccf11b392687913a27c03f2e06f9447";
      katexHash = "sha256-pnPq2ZJ82/p3Jbf6BoRsxD9vhO40vktwV0WyjF70jbA=";
      sqliteHash = "sha256-Tqnfwfbrk4Hukv77yobA2L7rogeZyUjohHyiMx7VP7A=";
      noticesHash = "sha256-BawRU3kog1I0cwmlspY14S9Gdur/BSaWCJ+koa6FhH8=";
      cargoHash = "sha256-oKxmMJewsTfHLT0iqQxUahRmSWa/dMlCK1425OjMwIQ=";
    };
  };
  workspaceLock = builtins.fromJSON (builtins.readFile ./pubspec-lock.json);
in
{
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        pname = "conduit-desktop";
        homepage = "https://github.com/cogwheel0/conduit";
        license = prev.lib.licenses.gpl3Only;
        system = prev.stdenv.hostPlatform.system;
        sourceInputs =
          p:
          let
            package = sourcePackages.aarch64-linux;
            src = p.fetchFromGitHub {
              owner = "cogwheel0";
              repo = "conduit";
              tag = "desktop-v${release.version}";
              hash = package.srcHash;
            };
            mermaid = p.fetchFromGitHub {
              owner = package.mermaidOwner;
              repo = package.mermaidRepo;
              rev = package.mermaidRev;
              hash = package.mermaidHash;
            };
            katex = p.fetchFromGitHub {
              owner = package.katexOwner;
              repo = package.katexRepo;
              rev = package.katexRev;
              hash = package.katexHash;
            };
          in
          {
            inherit src mermaid katex;
            sourceWithSubmodules = p.runCommand "conduit-desktop-${release.version}-source" { } ''
              cp -R ${src} "$out"
              chmod -R u+w "$out"
              mkdir -p "$out/third_party"
              rm -rf "$out/third_party/mermaid" "$out/third_party/katex"
              cp -R ${mermaid} "$out/third_party/mermaid"
              cp -R ${katex} "$out/third_party/katex"
            '';
          };
        cargoVendorProbeForHash =
          hash:
          let
            source = sourceInputs prev;
          in
          prev.rustPlatform.fetchCargoVendor {
            pname = "conduit-desktop-cargo-probe";
            inherit (release) version;
            src = source.sourceWithSubmodules;
            cargoRoot = "desktop";
            inherit hash;
          };
        update = rec {
          autoUpdate = true;
          updateGroup = pname;
          updateUrl = "https://github.com/cogwheel0/conduit";
          updateGithubReleases = true;
          updateRegex = "desktop-v(?P<version>[0-9.]+)";
          updateFilename = "overlays/conduit-desktop/default.nix";
          cargoVendorProbe = cargoVendorProbeForHash;
          updateScript = [
            "${prev.python3}/bin/python3"
            "${./update.py}"
            updateFilename
          ];
        };
      in
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        conduit-desktop = import ../../lib/mac-app.nix { inherit prev; } {
          inherit release;
          inherit pname homepage license;
          appName = "Conduit.app";
          installName = "Conduit Desktop.app";
          passthru = update;
          url =
            r:
            "https://github.com/cogwheel0/conduit/releases/download/desktop-v${r.version}/Conduit-${r.version}.dmg";
        };
      }
      //
        prev.lib.optionalAttrs (prev.stdenv.hostPlatform.isLinux && builtins.hasAttr system linuxPackages)
          {
            conduit-desktop = prev.stdenv.mkDerivation {
              inherit pname;
              inherit (release) version;
              src = prev.fetchurl {
                url = "https://github.com/cogwheel0/conduit/releases/download/desktop-v${release.version}/conduit-desktop_${release.version}-${debRevision}_${
                  linuxPackages.${system}.debArch
                }.deb";
                hash = linuxPackages.${system}.hash;
              };
              sourceRoot = ".";
              nativeBuildInputs = with prev; [
                autoPatchelfHook
                dpkg
                wrapGAppsHook3
              ];
              buildInputs = with prev; [
                glib
                gsettings-desktop-schemas
                gtk3
                libGL
                libsoup_3
                libxcb
                libxkbcommon
                stdenv.cc.cc.lib
                vulkan-loader
                webkitgtk_4_1
              ];
              unpackPhase = ''
                runHook preUnpack
                dpkg-deb -x "$src" .
                runHook postUnpack
              '';
              installPhase = ''
                runHook preInstall
                mkdir -p "$out/lib/conduit" "$out/bin" "$out/share"
                cp -a usr/lib/conduit/. "$out/lib/conduit/"
                ln -s ../lib/conduit/conduit-desktop "$out/bin/conduit-desktop"
                cp -a usr/share/applications usr/share/icons "$out/share/"
                substituteInPlace "$out/share/applications/conduit-desktop.desktop" \
                  --replace-fail "/usr/bin/conduit-desktop" "$out/bin/conduit-desktop"
                runHook postInstall
              '';
              passthru = update;
              meta = {
                inherit homepage license;
                description = "Native desktop client for Open WebUI, model endpoints and self-hosted agents";
                platforms = builtins.attrNames linuxPackages;
                mainProgram = pname;
                sourceProvenance = [ prev.lib.sourceTypes.binaryNativeCode ];
              };
            };
          }
      //
        prev.lib.optionalAttrs (prev.stdenv.hostPlatform.isLinux && builtins.hasAttr system sourcePackages)
          {
            conduit-desktop =
              let
                package = sourcePackages.${system};
                source = sourceInputs prev;
                inherit (source) sourceWithSubmodules;
                sqliteLibrary = prev.fetchurl {
                  url = "https://github.com/simolus3/sqlite3.dart/releases/download/sqlite3-${workspaceLock.packages.sqlite3.version}/libsqlite3.arm64.linux.so";
                  hash = package.sqliteHash;
                };
                notices = prev.fetchurl {
                  url = "https://github.com/cogwheel0/conduit/releases/download/desktop-v${release.version}/THIRD_PARTY_NOTICES-linux.md";
                  hash = package.noticesHash;
                };
                conduitDesktopApp = prev.rustPlatform.buildRustPackage {
                  pname = "conduit-desktop-app";
                  inherit (release) version;
                  src = sourceWithSubmodules;
                  cargoRoot = "desktop";
                  buildAndTestSubdir = "desktop";
                  inherit (package) cargoHash;
                  cargoBuildFlags = [
                    "-p"
                    "conduit-desktop"
                  ];
                  doCheck = false;
                  env.CONDUIT_VERSION = release.version;
                  nativeBuildInputs = with prev; [
                    pkg-config
                    cmake
                    rustPlatform.bindgenHook
                  ];
                  buildInputs = with prev; [
                    dbus
                    fontconfig
                    freetype
                    glib
                    gsettings-desktop-schemas
                    gtk3
                    libGL
                    libsoup_3
                    libX11
                    libXcursor
                    libXi
                    libXrandr
                    libxcb
                    libxkbcommon
                    libXext
                    vulkan-loader
                    wayland
                    wayland-scanner
                    webkitgtk_4_1
                  ];
                  meta = {
                    inherit homepage license;
                    description = "Native desktop client for Open WebUI, model endpoints and self-hosted agents";
                    platforms = builtins.attrNames sourcePackages;
                    mainProgram = pname;
                  };
                };
                conduitd = (prev.buildDartApplication.override { dart = prev.flutter.dart; }) (_finalAttrs: {
                  pname = "conduitd";
                  inherit (release) version;
                  src = sourceWithSubmodules;
                  sourceRoot = "conduit-desktop-${release.version}-source";
                  packageRoot = "";
                  pubspecLock = workspaceLock;
                  customSourceBuilders = prev.lib.genAttrs [
                    "file_picker"
                    "flutter_secure_storage_linux"
                    "flutter_webrtc"
                    "pdfium_dart"
                    "pdfium_flutter"
                    "pdfrx"
                    "sqlcipher_flutter_libs"
                    "sqlite3"
                    "sqlite3_flutter_libs"
                    "xdg_directories"
                  ] (_: { src, ... }: src);
                  sdkSourceBuilders = {
                    flutter =
                      name:
                      prev.runCommand "flutter-sdk-${name}" { passthru.packageRoot = "."; } ''
                        for path in '${prev.flutter}/packages/${name}' '${prev.flutter}/bin/cache/pkg/${name}'; do
                          if [ -d "$path" ]; then
                            ln -s "$path" "$out"
                            break
                          fi
                        done
                        if [ ! -e "$out" ]; then
                          echo 1>&2 'The Flutter SDK does not contain ${name}'
                          exit 1
                        fi
                      '';
                  };
                  nativeBuildInputs = [ prev.autoPatchelfHook ];
                  buildInputs = [ prev.stdenv.cc.cc.lib ];
                  buildPhase = ''
                    runHook preBuild
                    workspace="$PWD"
                    package_config="$workspace/.dart_tool/package_config.json"
                    build_runner="$(jq -r '.packages[] | select(.name == "build_runner") | .rootUri | sub("^file://"; "")' "$package_config")/bin/build_runner.dart"
                    for pubspec in packages/*/pubspec.yaml apps/*/pubspec.yaml; do
                      member="$(dirname "$pubspec")"
                      mkdir -p "$member/.dart_tool/pub"
                      printf '{"workspaceRoot":"%s"}\n' "$(realpath --relative-to="$member/.dart_tool/pub" "$workspace")" \
                        > "$member/.dart_tool/pub/workspace_ref.json"
                    done
                    sqlite_cache="$(sha256sum ${sqliteLibrary} | cut -d ' ' -f 1 | cut -c 1-8)"
                    for dir in . apps/daemon; do
                      mkdir -p "$dir/.dart_tool/hooks_runner/shared/sqlite3/build/download-$sqlite_cache"
                      cp ${sqliteLibrary} "$dir/.dart_tool/hooks_runner/shared/sqlite3/build/download-$sqlite_cache/libsqlite3.so"
                    done
                    (cd packages/conduit_core && echo '>>> build_runner conduit_core' && dart --packages="$package_config" "$build_runner" build)
                    (cd packages/conduit_protocol && echo '>>> build_runner conduit_protocol' && dart --packages="$package_config" "$build_runner" build)
                    (cd apps/daemon && echo '>>> dart build cli' && dart build cli -p "$package_config")
                    runHook postBuild
                  '';
                  dontDartInstall = true;
                  installPhase = ''
                    runHook preInstall
                    bundle="$(ls -d apps/daemon/build/cli/*/bundle)"
                    mkdir -p "$out/lib/conduit/conduitd"
                    cp -a "$bundle"/. "$out/lib/conduit/conduitd/"
                    mkdir -p "$out/lib/conduit/conduitd/model_logos"
                    cp assets/model_logos/catalog.json "$out/lib/conduit/conduitd/model_logos/"
                    runHook postInstall
                  '';
                  doInstallCheck = true;
                  installCheckPhase = ''
                    runHook preInstallCheck
                    (cd apps/daemon && dart --packages="$PWD/../../.dart_tool/package_config.json" tool/smoke.dart "$out/lib/conduit/conduitd/bin/conduitd")
                    runHook postInstallCheck
                  '';
                  meta = {
                    inherit homepage license;
                    description = "Conduit Desktop Dart daemon";
                    platforms = builtins.attrNames sourcePackages;
                    mainProgram = "conduitd";
                    sourceProvenance = [ prev.lib.sourceTypes.fromSource ];
                  };
                });
              in
              prev.stdenvNoCC.mkDerivation {
                inherit pname;
                inherit (release) version;
                src = sourceWithSubmodules;
                dontUnpack = true;
                dontConfigure = true;
                dontBuild = true;
                nativeBuildInputs = [ prev.wrapGAppsHook3 ];
                buildInputs = with prev; [
                  glib
                  gsettings-desktop-schemas
                  gtk3
                  libGL
                  libsoup_3
                  libxcb
                  libxkbcommon
                  vulkan-loader
                  webkitgtk_4_1
                ];
                installPhase = ''
                  runHook preInstall
                  mkdir -p "$out/lib/conduit" "$out/bin" "$out/share/applications" "$out/share/icons/hicolor"
                  install -m755 ${conduitDesktopApp}/bin/conduit-desktop "$out/lib/conduit/conduit-desktop"
                  cp -a ${conduitd}/lib/conduit/conduitd "$out/lib/conduit/"
                  cp -a ${sourceWithSubmodules}/desktop/packaging/linux/icons/. "$out/share/icons/hicolor/"
                  install -Dm644 ${sourceWithSubmodules}/desktop/packaging/linux/conduit-desktop.desktop \
                    "$out/share/applications/conduit-desktop.desktop"
                  install -Dm644 ${notices} "$out/lib/conduit/THIRD_PARTY_NOTICES.md"
                  install -Dm644 ${sourceWithSubmodules}/LICENSE "$out/share/doc/conduit-desktop/LICENSE"
                  substituteInPlace "$out/share/applications/conduit-desktop.desktop" \
                    --replace-fail "/usr/bin/conduit-desktop" "$out/bin/conduit-desktop"
                  ln -s ../lib/conduit/conduit-desktop "$out/bin/conduit-desktop"
                  runHook postInstall
                '';
                passthru = update;
                meta = {
                  inherit homepage license;
                  description = "Native desktop client for Open WebUI, model endpoints and self-hosted agents";
                  platforms = builtins.attrNames sourcePackages;
                  mainProgram = pname;
                  sourceProvenance = [ prev.lib.sourceTypes.fromSource ];
                };
              };
          }
    )
  ];
}
