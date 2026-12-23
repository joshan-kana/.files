_:
let
  release = {
    version = "1.9.1";
    hash = "sha256-irskQPEg8wz1nktYwPxr1i+OxCS61ZgGrL87eytXs/w=";
  };
  linuxPackages = {
    x86_64-linux = {
      hash = "sha256-tWdHeohXvunjcbfqPenR68m4motD5+rEMgOUhepQ+x0=";
    };
  };
  sourcePackages = {
    aarch64-linux = {
      hash = "sha256-Er9PIOWLI2Pki7rmWLCBev+oDPknuhikt18rmOMGxzU=";
      npmDepsHash = "sha256-y6uWKbgk2tdaOLbp+wYRdXg4wpYD0cC1zDZxXrlmW7w=";
    };
  };
in
{
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        pname = "clawcontrol";
        homepage = "https://clawcontrol.app/";
        license = prev.lib.licenses.mit;
        system = prev.stdenv.hostPlatform.system;
        update = {
          autoUpdate = true;
          updateGroup = pname;
          updateUrl = "https://github.com/jakeledwards/ClawControl";
          updateGithubReleases = true;
          updateFilename = "overlays/clawcontrol/default.nix";
        };
      in
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        clawcontrol = import ../../lib/mac-app.nix { inherit prev; } {
          inherit
            release
            pname
            homepage
            license
            ;
          passthru = update;
          appName = "ClawControl.app";
          url =
            r:
            "https://github.com/jakeledwards/ClawControl/releases/download/v${r.version}/ClawControl-${r.version}-universal-mac.zip";
          unpacker = prev.unzip;
        };
      }
      //
        prev.lib.optionalAttrs (prev.stdenv.hostPlatform.isLinux && builtins.hasAttr system linuxPackages)
          {
            clawcontrol = prev.appimageTools.wrapType2 {
              inherit pname;
              inherit (release) version;
              src = prev.fetchurl {
                url = "https://github.com/jakeledwards/ClawControl/releases/download/v${release.version}/ClawControl-${release.version}.AppImage";
                hash = linuxPackages.${system}.hash;
              };
              passthru = update;
              meta = {
                inherit homepage license;
                description = "Cross-platform desktop and mobile client for OpenClaw";
                platforms = builtins.attrNames linuxPackages;
                mainProgram = pname;
                sourceProvenance = [ prev.lib.sourceTypes.binaryNativeCode ];
              };
            };
          }
      //
        prev.lib.optionalAttrs (prev.stdenv.hostPlatform.isLinux && builtins.hasAttr system sourcePackages)
          {
            clawcontrol = prev.buildNpmPackage (_finalAttrs: {
              pname = "clawcontrol";
              inherit (release) version;
              src = prev.fetchFromGitHub {
                owner = "jakeledwards";
                repo = "ClawControl";
                tag = "v${release.version}";
                hash = sourcePackages.${system}.hash;
              };
              npmDepsHash = sourcePackages.${system}.npmDepsHash;
              env.ELECTRON_SKIP_BINARY_DOWNLOAD = "1";
              nativeBuildInputs = [
                prev.copyDesktopItems
                prev.makeWrapper
              ];
              buildInputs = [ prev.electron ];
              buildPhase = ''
                runHook preBuild
                ./node_modules/.bin/vite build
                runHook postBuild
              '';
              installPhase = ''
                runHook preInstall
                mkdir -p "$out/lib/clawcontrol" "$out/bin"
                cp -r package.json dist dist-electron build "$out/lib/clawcontrol/"
                makeWrapper "${prev.lib.getExe prev.electron}" "$out/bin/clawcontrol" \
                  --add-flags "$out/lib/clawcontrol"
                mkdir -p "$out/share/icons/hicolor/512x512/apps"
                cp build/icon.png "$out/share/icons/hicolor/512x512/apps/clawcontrol.png"
                runHook postInstall
              '';
              desktopItems = [
                (prev.makeDesktopItem {
                  name = "clawcontrol";
                  desktopName = "ClawControl";
                  exec = "clawcontrol";
                  icon = "clawcontrol";
                  comment = "Cross-platform desktop and mobile client for OpenClaw";
                  categories = [ "Utility" ];
                })
              ];
              passthru = update;
              meta = {
                inherit homepage license;
                description = "Cross-platform desktop and mobile client for OpenClaw";
                platforms = builtins.attrNames sourcePackages;
                mainProgram = pname;
                sourceProvenance = [ prev.lib.sourceTypes.fromSource ];
              };
            });
          }
    )
  ];
}
