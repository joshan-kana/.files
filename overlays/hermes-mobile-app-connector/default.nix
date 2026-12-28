_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        version = "2.0.5";
        rev = "4a7abc778fede0b4b7fe74c08969bb131dc47b93";
        src = prev.fetchFromGitHub {
          owner = "NousResearch";
          repo = "hermes-official-plugins";
          inherit rev;
          hash = "sha256-WDibOiQJhS5HK2zB+fDM+kufclLZrguhku7J0Y19gJQ=";
        };
        patched = prev.applyPatches {
          name = "hermes-official-plugins-patched";
          inherit src;
          patches = [ ../../patches/hermes-mobile-app-connector/quiet-prompts-while-active.patch ];
        };
      in
      {
        hermes-mobile-app-connector =
          prev.runCommand "hermes-mobile-app-connector-${version}"
            {
              inherit src version;
              dontUnpack = true;
              passthru = rec {
                autoUpdate = false;
                updateUrl = "https://github.com/NousResearch/hermes-official-plugins";
                updateRegex = ''(?m)^version:\s*"(?P<version>[0-9.]+)"$'';
                updateBranch = "main";
                updateVersionFile = "hermes-mobile-app-connector/plugin.yaml";
                updateFilename = "overlays/hermes-mobile-app-connector/default.nix";
                updateScript = [
                  "${prev.python3}/bin/python3"
                  "${../../scripts/update-version.py}"
                  updateFilename
                  prev.stdenv.hostPlatform.system
                ];
              };
              meta = {
                description = "Hermes Mobile connector plugin with prompt pushes held back while a computer is active";
                license = prev.lib.licenses.mit;
              };
            }
            ''
              mkdir -p "$out"
              cp -r ${patched}/hermes-mobile-app-connector/. "$out/"
            '';
      }
    )
  ];
}
