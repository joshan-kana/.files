_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        version = "0.360.0";
        rev = "6e9e35955102d54f54f8c9150a263117fc7d98cd";
        src = prev.fetchFromGitHub {
          owner = "kaishi00";
          repo = "hermes-conduit-notifier";
          inherit rev;
          hash = "sha256-zxwzjvpy0/MuW5bK8DI83jJ8D+ZVqp9oKv0BfEmEHpQ=";
        };
      in
      {
        hermes-conduit-notifier =
          prev.runCommand "hermes-conduit-notifier-${version}"
            {
              inherit src version;
              dontUnpack = true;
              passthru = rec {
                autoUpdate = true;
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
