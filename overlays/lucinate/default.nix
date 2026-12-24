_:
let
  version = "1.29.0";
  pname = "lucinate";
in
{
  nixpkgs.overlays = [
    (final: prev: {
      lucinate = prev.buildGoModule (finalAttrs: {
        inherit pname version;
        src = prev.fetchFromGitHub {
          owner = "lucinate-ai";
          repo = "lucinate";
          tag = "v${version}";
          hash = "sha256-0iAp1oxwhibSkVBmgkHexABQGORVeultn0HuT+oZ92Y=";
        };
        vendorHash = "sha256-dksqlQyzz+5xkUclgWBbjzWg8ziBVFxB+ORIinYoJJ0=";
        nativeCheckInputs = [ prev.git ];
        patches = [
          ../../patches/lucinate/hermes-session-authority.patch
          ../../patches/lucinate/hermes-skill-history.patch
          ../../patches/lucinate/herdr-integration.patch
        ];
        ldflags = [
          "-s"
          "-w"
          "-X"
          "github.com/lucinate-ai/lucinate/internal/version.Version=${finalAttrs.version}"
        ];
        passthru = rec {
          autoUpdate = false;
          updateGroup = pname;
          updateFilename = "overlays/lucinate/default.nix";
          updateUrl = "https://github.com/lucinate-ai/lucinate";
          updateGithubReleases = true;
          updateRegex = "^v([0-9]+\\.[0-9]+\\.[0-9]+)$";
          updateScript = [
            "${prev.python3}/bin/python3"
            "${../../scripts/update-version.py}"
            updateFilename
            final.stdenv.hostPlatform.system
          ];
        };
        meta = {
          description = "Terminal-native chat client for OpenClaw, Hermes, Ollama and OpenAI-compatible providers";
          homepage = "https://lucinate.ai";
          license = prev.lib.licenses.asl20;
          mainProgram = pname;
          platforms = [
            "aarch64-darwin"
            "aarch64-linux"
            "x86_64-linux"
          ];
          sourceProvenance = [ prev.lib.sourceTypes.fromSource ];
        };
      });
    })
  ];
}
