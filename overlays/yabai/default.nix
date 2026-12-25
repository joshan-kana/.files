_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        yabai =
          let
            version = "7.1.25";
          in
          prev.yabai.overrideAttrs (old: {
            inherit version;
            src = prev.fetchFromGitHub {
              owner = "asmvik";
              repo = "yabai";
              rev = "b96339d1f8c2bbb45387154da830e96c987a116c";
              hash = "sha256-1/mI43/LfrhZnpi4IFuZPjKvYQFOJ7fwADxEbFlqcjw=";
            };
            passthru = (old.passthru or { }) // rec {
              autoUpdate = false;
              updateUrl = "https://github.com/asmvik/yabai";
              updateRegex = ''(?m)^VERSION="(?P<version>[0-9.]+)"$'';
              updateBranch = "master";
              updateVersionFile = "scripts/install.sh";
              updateFilename = "overlays/yabai/default.nix";
              updateScript = [
                "${prev.python3}/bin/python3"
                "${../../scripts/update-version.py}"
                updateFilename
                prev.stdenv.hostPlatform.system
              ];
            };
          });
      }
    )
  ];
}
