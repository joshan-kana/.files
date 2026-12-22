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
            rev = "f8af18119e300bcc4bc6afaa49058ece21fc52d2";
            hash = "sha256-V6LdAeAgj6EB5lCLenZ4pzUrlJnXBUJDvNTmzm4h33w=";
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
