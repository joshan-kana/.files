_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        version = "2.1.0";
        rev = "33c891aec59b045d53af2ac72910421b17b1d489";
        src = prev.fetchFromGitHub {
          owner = "NousResearch";
          repo = "hermes-official-plugins";
          inherit rev;
          hash = "sha256-I82SNVYR/msTc6Tu2ZObYpV7H2UMcz6TDPiD0Vz0XdU=";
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
