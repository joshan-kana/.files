_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isLinux {
        domovushka = prev.stdenv.mkDerivation {
          pname = "domovushka";
          version = "0-unstable-2026-11-02";

          src = prev.fetchFromGitHub {
            owner = "rabfulton";
            repo = "VRM";
            rev = "990b1e419c8aa675954204a0c3ee0604c9e0ba8c";
            fetchSubmodules = true;
            hash = "sha256-0jeDEMxKmZVvoSNbo8FBEWRWxqKw+sajLkx/7UzgAHc=";
          };

          nativeBuildInputs = with prev; [
            cmake
            makeWrapper
            pkg-config
            python3
            wayland-scanner
          ];
          buildInputs = with prev; [
            cairo
            libepoxy
            libglvnd
            wayland
            wayland-protocols
          ];
          dontUseCmakeConfigure = true;
          postPatch = ''
            substituteInPlace deps/ozz-animation/include/ozz/base/maths/internal/simd_math_ref-inl.h \
              --replace-fail 'const SimdFloat4 ret = {_f[0], _f[1], _f[2]};' \
                'const SimdFloat4 ret = {_f[0], _f[1], _f[2], 0.f};'
          '';
          makeFlags = [ "WINDOW_BACKEND=wayland" ];

          installPhase = ''
            runHook preInstall
            make install WINDOW_BACKEND=wayland PREFIX="$out" PYTHON=${prev.python3}/bin/python3
            runHook postInstall
          '';

          postFixup = ''
            for executable in domovushka domovushka-mcp; do
              sed -i "1s|^#!.*$|#!${
                prev.python3.withPackages (ps: [
                  ps.pyside6
                  ps.keyring
                ])
              }/bin/python3|" "$out/bin/$executable"
              wrapProgram "$out/bin/$executable" \
                --prefix PYTHONPATH : "$out/lib/python${prev.python3.pythonVersion}/site-packages" \
                --prefix QT_PLUGIN_PATH : "${prev.qt6.qtwayland}/lib/qt-6/plugins" \
                --prefix QML_IMPORT_PATH : "${prev.qt6.qtdeclarative}/lib/qt-6/qml"
            done
          '';

          passthru = {
            autoUpdate = false;
            updateMode = "branch";
          };
          meta = {
            description = "Interactive 3D desktop companion for Wayland";
            homepage = "https://github.com/rabfulton/VRM";
            license = prev.lib.licenses.mit;
            platforms = prev.lib.platforms.linux;
            mainProgram = "domovushka";
          };
        };
      }
    )
  ];
}
