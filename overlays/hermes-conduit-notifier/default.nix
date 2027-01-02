_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        version = "0.367.0";
        rev = "f6c6e303d7078490a08309994468532c97456678";
        src = prev.fetchFromGitHub {
          owner = "kaishi00";
          repo = "hermes-conduit-notifier";
          inherit rev;
          hash = "sha256-QjVIPg8qYN0N9fh2+BvsaI3V/37kTphlJGmzOZWlJ5c=";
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
