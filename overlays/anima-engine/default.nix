_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isLinux {
        anima-engine = prev.rustPlatform.buildRustPackage rec {
          pname = "anima-engine";
          version = "1.6.0";

          src = prev.fetchFromGitHub {
            owner = "Alexandru2984";
            repo = "animaEngine";
            tag = "v${version}";
            hash = "sha256-VdFLcealZeCfhYnYTgVBuwR646/0EJOhX/7koMLpapQ=";
          };

          cargoHash = "sha256-vjgHj0dlL+X/cepX9Obwu6Uch66EMQ/6DlvsMZ2lkS8=";
          # Release-profile tests link large GPU test binaries. Check the installed executable instead.
          doCheck = false;
          nativeBuildInputs = with prev; [
            pkg-config
            makeWrapper
            patchelf
          ];
          buildInputs = with prev; [
            alsa-lib
            libxkbcommon
            wayland
          ];

          postInstall = ''
            mv "$out/bin/anima_engine" "$out/bin/anima-engine"
            install -Dm644 data/eu.animaengine.Anima.desktop "$out/share/applications/eu.animaengine.Anima.desktop"
            install -Dm644 data/eu.animaengine.Anima.metainfo.xml "$out/share/metainfo/eu.animaengine.Anima.metainfo.xml"
            install -Dm644 data/anima-engine.svg "$out/share/icons/hicolor/scalable/apps/anima-engine.svg"
            install -Dm644 data/anima-engine.1 "$out/share/man/man1/anima-engine.1"
            install -Dm644 data/THIRD-PARTY-LICENSES.txt "$out/share/doc/anima-engine/THIRD-PARTY-LICENSES.txt"
          '';

          postFixup = ''
            patchelf --add-rpath "${
              prev.lib.makeLibraryPath [
                prev.libxkbcommon
                prev.wayland
                prev.libx11
                prev.libxcursor
                prev.libxi
                prev.libxrandr
                prev.libGL
                prev.vulkan-loader
              ]
            }" "$out/bin/anima-engine"
            wrapProgram "$out/bin/anima-engine" --set-default ANIMA_USE_WAYLAND_NATIVE 1
          '';

          doInstallCheck = true;
          installCheckPhase = ''
            runHook preInstallCheck
            test "$("$out/bin/anima-engine" --version)" = "anima-engine ${version}"
            runHook postInstallCheck
          '';

          passthru = {
            autoUpdate = true;
            updateFilename = "overlays/anima-engine/default.nix";
          };

          meta = {
            description = "Animated desktop companions with native Wayland support";
            homepage = "https://github.com/Alexandru2984/animaEngine";
            license = prev.lib.licenses.mit;
            mainProgram = "anima-engine";
            platforms = prev.lib.platforms.linux;
          };
        };
      }
    )
  ];
}
