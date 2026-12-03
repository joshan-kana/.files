_:
let
  release = {
    version = "10.0.0";
    hashes = {
      x86_64-linux = "sha256-tEFYvmSZxvs4E7WQTQAPcu9Nk8Do9upmllAeV1mV2po=";
      aarch64-linux = "sha256-0SdqBSpfudii7earUsf3WqW8wvbwHGoN4ljaC4hqH/c=";
      aarch64-darwin = "sha256-kJXMjEbxIGI31pDH4Ub62g1y2/f0DANc1f0hi2gMLes=";
    };
  };
in
{
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        system = prev.stdenv.hostPlatform.system;
        pname = "onlyoffice-desktopeditors";
        passthru = {
          autoUpdate = true;
          updateGroup = pname;
          updateUrl = "https://github.com/ONLYOFFICE/DesktopEditors";
          updateGithubReleases = true;
          updateFilename = "overlays/onlyoffice/default.nix";
        };
      in
      prev.lib.optionalAttrs (prev.stdenv.hostPlatform.isLinux && builtins.hasAttr system release.hashes)
        {
          onlyoffice-desktopeditors =
            let
              derivation = prev.stdenv.mkDerivation {
                inherit pname passthru;
                inherit (release) version;
                src = prev.fetchurl {
                  url = "https://github.com/ONLYOFFICE/DesktopEditors/releases/download/v${release.version}/onlyoffice-desktopeditors-${
                    if prev.stdenv.hostPlatform.isAarch64 then "aarch64" else "x64"
                  }.tar.xz";
                  hash = release.hashes.${system};
                };
                sourceRoot = ".";
                nativeBuildInputs = with prev; [
                  autoPatchelfHook
                  makeWrapper
                ];
                buildInputs = with prev; [
                  alsa-lib
                  at-spi2-atk
                  at-spi2-core
                  atk
                  cairo
                  cups
                  curl
                  gst_all_1.gst-plugins-base
                  gst_all_1.gstreamer
                  gtk3
                  libGL
                  libgbm
                  libnotify
                  libpulseaudio
                  libx11
                  libxdamage
                  libxrandr
                  nspr
                  nss
                  pango
                  qt5.qtbase
                  qt5.qtdeclarative
                  qt5.qtwayland
                ];
                dontWrapQtApps = true;
                installPhase = ''
                  runHook preInstall
                  mkdir -p "$out/bin" "$out/lib" "$out/share"
                  cp -r opt/onlyoffice/desktopeditors "$out/lib/desktopeditors"
                  cp -r usr/share/applications usr/share/icons "$out/share/"
                  makeWrapper "$out/lib/desktopeditors/DesktopEditors" "$out/bin/onlyoffice-desktopeditors" \
                    --run "cd $out/lib/desktopeditors" \
                    --prefix LD_LIBRARY_PATH : "$out/lib/desktopeditors:${
                      prev.lib.makeLibraryPath [
                        prev.curl
                        prev.libGL
                        prev.libpulseaudio
                        prev.gcc-unwrapped.lib
                        prev.libudev0-shim
                      ]
                    }" \
                    --add-flags "--system-title-bar" \
                    --set QT_QPA_PLATFORM xcb \
                    --set QT_XKB_CONFIG_ROOT "${prev.xkeyboard_config}/share/X11/xkb" \
                    --set QTCOMPOSE "${prev.libx11.out}/share/X11/locale"
                  substituteInPlace "$out/share/applications/onlyoffice-desktopeditors.desktop" \
                    --replace-fail "/usr/bin/onlyoffice-desktopeditors" "$out/bin/onlyoffice-desktopeditors"
                  runHook postInstall
                '';
                meta = {
                  homepage = "https://www.onlyoffice.com/";
                  license = prev.lib.licenses.agpl3Plus;
                  platforms = [
                    "x86_64-linux"
                    "aarch64-linux"
                  ];
                  mainProgram = pname;
                  sourceProvenance = [ prev.lib.sourceTypes.binaryNativeCode ];
                };
              };
            in
            prev.buildFHSEnv {
              inherit pname;
              inherit (release) version;
              targetPkgs = _: [
                prev.curl
                derivation
              ];
              runScript = "/bin/onlyoffice-desktopeditors";
              extraInstallCommands = ''
                mkdir -p "$out/share"
                cp -r ${derivation}/share/applications "$out/share/"
                ln -s ${derivation}/share/icons "$out/share/icons"
                substituteInPlace "$out/share/applications/onlyoffice-desktopeditors.desktop" \
                  --replace-fail "${derivation}/bin/onlyoffice-desktopeditors" "$out/bin/onlyoffice-desktopeditors"
              '';
              passthru = passthru // {
                inherit derivation;
                inherit (derivation) src;
              };
              inherit (derivation) meta;
            };
        }
      // prev.lib.optionalAttrs (system == "aarch64-darwin") {
        onlyoffice-desktopeditors = import ../../lib/mac-app.nix { inherit prev; } {
          inherit pname passthru;
          release = release // {
            hash = release.hashes.${system};
          };
          appName = "ONLYOFFICE.app";
          homepage = "https://www.onlyoffice.com/";
          license = prev.lib.licenses.agpl3Plus;
          url =
            r:
            "https://github.com/ONLYOFFICE/DesktopEditors/releases/download/v${r.version}/ONLYOFFICE-arm.dmg";
        };
      }
    )
  ];
}
