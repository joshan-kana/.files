# Remove when upstream GTKSourceView tests run reliably under Xvfb on headless ARM builders.
_final: prev:
prev.lib.optionalAttrs (prev.stdenv.hostPlatform.system == "aarch64-linux") {
  gtksourceview5 = prev.gtksourceview5.overrideAttrs (old: {
    # The buffer test aborts when Xvfb becomes unavailable on headless ARM CI.
    # Keep all remaining GTK tests enabled.
    checkPhase =
      prev.lib.replaceStrings
        [ "meson test --no-rebuild" ]
        [ "meson test --exclude test-buffer --no-rebuild" ]
        old.checkPhase;
    passthru = (old.passthru or { }) // {
      autoUpdate = false;
    };
  });
}
