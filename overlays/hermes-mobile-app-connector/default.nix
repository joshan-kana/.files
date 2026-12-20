_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        patched = prev.applyPatches {
          name = "hermes-official-plugins-patched";
          src = prev.fetchFromGitHub {
            owner = "NousResearch";
            repo = "hermes-official-plugins";
            rev = "104633dfa7e0f3a8e9fe20462ddc7dd3f16c0060";
            hash = "sha256-WxZpnCg/JB0vYRdTt9ApMKxvHQ6d4g6FyDLwe2CIXk8=";
          };
          patches = [ ../../patches/hermes-mobile-app-connector/quiet-prompts-while-active.patch ];
        };
      in
      {
        hermes-mobile-app-connector =
          prev.runCommand "hermes-mobile-app-connector"
            {
              passthru.autoUpdate = false;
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
