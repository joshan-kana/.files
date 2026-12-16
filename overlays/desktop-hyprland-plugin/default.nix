_: {
  nixpkgs.overlays = [
    (
      final: prev:
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isLinux {
        desktop-hyprland-plugin = final.stdenv.mkDerivation {
          pname = "desktop-hyprland-plugin";
          version = "0.1.0";
          src = ../../modules/desktop/hyprland/plugin;
          nativeBuildInputs = [ final.pkg-config ];
          buildInputs = final.hyprland.buildInputs ++ [
            final.hyprland.dev
            final.libGL
            final.wayland
            final.lua5_4
          ];
          buildPhase = ''
            runHook preBuild
            $CXX -std=c++23 -O2 -fPIC -shared -Wall -Wextra \
              main.cpp -o desktop-hyprland-plugin.so \
              $(pkg-config --cflags hyprland egl glesv2 lua) \
              $(pkg-config --libs egl glesv2 lua)
            runHook postBuild
          '';
          installPhase = ''
            runHook preInstall
            install -Dm755 desktop-hyprland-plugin.so "$out/lib/libdesktop-hyprland-plugin.so"
            runHook postInstall
          '';
        };
      }
    )
  ];
}
