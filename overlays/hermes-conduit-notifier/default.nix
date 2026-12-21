_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        version = "0.321.0";
        rev = "9de612feb71786d295d9b9805913dbe7a834f9ee";
        src = prev.applyPatches {
          name = "hermes-conduit-notifier-source";
          src = prev.fetchFromGitHub {
            owner = "kaishi00";
            repo = "hermes-conduit-notifier";
            inherit rev;
            hash = "sha256-ckbCbgqdidi+6W9Wkc0viHyJRf77sJeW5qXrwSpwUHw=";
          };
          patches = [ ../../patches/hermes-conduit-notifier/explanation-boards.patch ];
        };
      in
      {
        hermes-conduit-notifier =
          prev.runCommand "hermes-conduit-notifier-${version}"
            {
              inherit src version;
              dontUnpack = true;
              passthru = rec {
                autoUpdate = false;
                updateUrl = "https://github.com/kaishi00/hermes-conduit-notifier";
                updateRegex = ''(?m)^version:\s*(?P<version>[0-9.]+)$'';
                updateBranch = "main";
                updateVersionFile = "plugin.yaml";
                updateFilename = "overlays/hermes-conduit-notifier/default.nix";
                updateScript = [
                  "${prev.python3}/bin/python3"
                  "${../../scripts/update-version.py}"
                  updateFilename
                  prev.stdenv.hostPlatform.system
                ];
              };
              meta = {
                description = "Hermes Conduit notifier plugin";
                homepage = "https://github.com/kaishi00/hermes-conduit-notifier";
                license = prev.lib.licenses.mit;
              };
            }
            ''
              mkdir -p "$out"
              cp -r ${src}/. "$out/"
            '';
      }
    )
  ];
}
