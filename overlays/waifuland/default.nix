_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      prev.lib.optionalAttrs
        (
          prev.stdenv.hostPlatform.isLinux
          && (prev.stdenv.hostPlatform.isx86_64 || prev.stdenv.hostPlatform.isAarch64)
        )
        {
          waifuland = prev.stdenv.mkDerivation {
            pname = "waifuland";
            version = "0-unstable-2026-11-11";

            src = prev.fetchFromGitHub {
              owner = "shinkuan";
              repo = "Waifuland";
              rev = "f63acf425ee0b739ae0a3a0d939d5a699e775adf";
              hash = "sha256-XgpDB9fH2hgulJwncWyrxLXbTPV1VsAlEvwSnOlZF1k=";
            };

            nativeBuildInputs = with prev; [
              cmake
              copyDesktopItems
              makeWrapper
              pkg-config
              unzip
              wayland-scanner.bin
            ];

            buildInputs = with prev; [
              wayland
              libGLU
              libglvnd
              libffi
            ];

            postPatch = ''
              unzip -q ${
                prev.fetchurl {
                  url = "https://cubism.live2d.com/sdk-native/bin/CubismSdkForNative-5-r.5.zip";
                  hash = "sha256-f/Oku8GcCocollqlIqt36xGyUpFkU+aKinjTtxGIuxI=";
                }
              }
              mkdir -p thirdParty/glew
              tar xf ${prev.glew.src} -C thirdParty/glew --strip-components=1
              substituteInPlace CMakeLists.txt \
                --replace-fail 'pkg_get_variable(WAYLAND_SCANNER wayland-scanner wayland_scanner)' 'find_program(WAYLAND_SCANNER wayland-scanner REQUIRED)'
              substituteInPlace src/main.cpp \
                --replace-fail 'killall -s' '${prev.psmisc}/bin/killall -s'
            ''
            + prev.lib.optionalString prev.stdenv.hostPlatform.isAarch64 ''
              substituteInPlace CMakeLists.txt \
                --replace-fail '/lib/linux/x86_64/libLive2DCubismCore.a' '/lib/experimental/linux/arm64/libLive2DCubismCore.a'
            '';

            installPhase = ''
              runHook preInstall
              install -Dm755 bin/waifuland "$out/bin/waifuland"
              install -Dm755 ../waifuland-ctl "$out/bin/waifuland-ctl"
              runHook postInstall
            '';

            desktopItems = [
              (prev.makeDesktopItem {
                name = "waifuland";
                desktopName = "Waifuland";
                comment = "Live2D desktop companion";
                exec = "waifuland";
                icon = "face-smile";
                categories = [ "Utility" ];
              })
            ];

            postFixup = ''
              wrapProgram "$out/bin/waifuland-ctl" --prefix PATH : ${
                prev.lib.makeBinPath [
                  prev.coreutils
                  prev.socat
                  prev.python3
                ]
              }
            '';

            passthru = {
              autoUpdate = false;
              updateMode = "branch=wlr-layer-shell";
              updateFilename = "overlays/waifuland/default.nix";
            };

            meta = {
              description = "Native Wayland Live2D character viewer";
              homepage = "https://github.com/shinkuan/Waifuland";
              license = prev.lib.licenses.unfree;
              platforms = [
                "aarch64-linux"
                "x86_64-linux"
              ];
              sourceProvenance = with prev.lib.sourceTypes; [
                fromSource
                binaryNativeCode
              ];
              mainProgram = "waifuland";
            };
          };
        }
    )
  ];
}
