_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        pname = "tinytuya";
        version = "1.22.1";
      in
      {
        tinytuya = prev.python3Packages.buildPythonPackage {
          inherit pname version;
          pyproject = true;

          src = prev.fetchFromGitHub {
            owner = "jasonacox";
            repo = "tinytuya";
            tag = "v${version}";
            hash = "sha256-tzg5kHQeHraDpQM/xac3IQodfTli+j1VYRrCl2i3ynw=";
          };

          build-system = [ prev.python3Packages.setuptools ];

          dependencies = with prev.python3Packages; [
            colorama
            cryptography
            requests
          ];

          # Tests require real network resources.
          doCheck = false;

          pythonImportsCheck = [ "tinytuya" ];

          passthru = {
            autoUpdate = true;
            updateUrl = "https://github.com/jasonacox/tinytuya";
            updateGithubReleases = true;
            updateRegex = "^v([0-9]+\\.[0-9]+\\.[0-9]+)$";
            updateFilename = "overlays/tinytuya/default.nix";
          };

          meta = {
            description = "Python API for Tuya WiFi smart devices using a direct local area network (LAN) connection or the cloud (TuyaCloud API)";
            homepage = "https://github.com/jasonacox/tinytuya";
            changelog = "https://github.com/jasonacox/tinytuya/releases/tag/v${version}";
            license = prev.lib.licenses.mit;
          };
        };
      }
    )
  ];
}
