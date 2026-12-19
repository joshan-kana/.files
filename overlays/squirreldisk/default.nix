_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        pname = "squirreldisk";
        version = "2.7.0";
        homepage = "https://www.squirreldisk.com";
        license = prev.lib.licenses.agpl3Only;
        passthru = {
          autoUpdate = true;
          updateGroup = pname;
          updateFilename = "overlays/squirreldisk/default.nix";
          updateUrl = "https://github.com/adileo/squirreldisk";
        };
      in
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        squirreldisk = import ../../lib/mac-app.nix { inherit prev; } {
          release = {
            inherit version;
            hash = "sha256-J6HxEOOHmV2AgFZpNmYXXKFuLmBDwrzO8wfkd1yBMUI=";
          };
          inherit pname;
          appName = "SquirrelDisk.app";
          inherit homepage license;
          inherit passthru;
          unpacker = prev.unzip;
          url =
            _:
            "https://github.com/adileo/squirreldisk/releases/download/v${version}/SquirrelDisk-macOS-app.zip";
        };
      }
      // prev.lib.optionalAttrs (prev.stdenv.hostPlatform.system == "aarch64-linux") {
        squirreldisk = prev.rustPlatform.buildRustPackage {
          inherit pname version;
          src = prev.fetchFromGitHub {
            owner = "adileo";
            repo = "squirreldisk";
            rev = "v${version}";
            hash = "sha256-FYs5TZTroggFWxbBh4EDLziGapJ2Vj7iGCFsjD/zcOM=";
          };
          cargoHash = "sha256-V0iZO38t5MWpD+yNYsg42u12eEBw/5iBpfFrqgawOFs=";
          nativeBuildInputs = with prev; [
            pkg-config
            makeWrapper
          ];
          buildInputs = with prev; [
            alsa-lib
            stdenv.cc.cc.lib
            libxkbcommon
            wayland
            libGL
            libx11
            libxcursor
            libxi
            libxrandr
          ];
          postInstall = ''
            install -Dm444 packaging/linux/squirreldisk.desktop "$out/share/applications/squirreldisk.desktop"
            install -Dm444 assets/icon/icon-256.png "$out/share/icons/hicolor/256x256/apps/squirreldisk.png"
            wrapProgram "$out/bin/squirreldisk" --prefix LD_LIBRARY_PATH : ${
              prev.lib.makeLibraryPath [
                prev.libGL
                prev.libxkbcommon
                prev.wayland
              ]
            }
          '';
          inherit passthru;
          meta = {
            inherit homepage license;
            platforms = [ "aarch64-linux" ];
            mainProgram = pname;
          };
        };
      }
      // prev.lib.optionalAttrs (prev.stdenv.hostPlatform.system == "x86_64-linux") {
        squirreldisk = prev.stdenv.mkDerivation {
          inherit pname version;
          src = prev.fetchurl {
            url = "https://github.com/adileo/squirreldisk/releases/download/v${version}/SquirrelDisk-Linux-x86_64.tar.gz";
            hash = "sha256-qjzbl+HtoYanNy3vVQrmi8PA6TqhSkXiHLF08E08u7U=";
          };
          nativeBuildInputs = with prev; [
            autoPatchelfHook
            makeWrapper
          ];
          buildInputs = with prev; [
            alsa-lib
            stdenv.cc.cc.lib
            libxkbcommon
            wayland
            libGL
            vulkan-loader
          ];
          installPhase = ''
            runHook preInstall
            install -Dm755 squirreldisk "$out/bin/squirreldisk"
            install -Dm644 squirreldisk.desktop "$out/share/applications/squirreldisk.desktop"
            install -Dm644 squirreldisk.png "$out/share/icons/hicolor/256x256/apps/squirreldisk.png"
            wrapProgram "$out/bin/squirreldisk" --prefix LD_LIBRARY_PATH : ${
              prev.lib.makeLibraryPath [
                prev.libGL
                prev.libxkbcommon
                prev.wayland
                prev.vulkan-loader
              ]
            }
            runHook postInstall
          '';
          inherit passthru;
          meta = {
            inherit homepage license;
            platforms = [ "x86_64-linux" ];
            sourceProvenance = [ prev.lib.sourceTypes.binaryNativeCode ];
            mainProgram = pname;
          };
        };
      }
    )
  ];
}
