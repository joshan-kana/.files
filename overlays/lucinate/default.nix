_:
let
  version = "1.29.1";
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
          hash = "sha256-kSkaNpVrFPs9wisB+4MikmeDZtf3JscfCmkTXv2twwU=";
        };
        vendorHash = "sha256-AMBs8Fj/T0uFT4ml5kIc/YpwYY9BUX8rxyz1qsqE+78=";
        nativeCheckInputs = [ prev.git ];
        patches = [
          ../../patches/lucinate/hermes-session-authority.patch
          ../../patches/lucinate/hermes-skill-history.patch
          ../../patches/lucinate/herdr-integration.patch
          ../../patches/lucinate/streaming-deltas.patch
          ../../patches/lucinate/session-browser-loading.patch
          ../../patches/lucinate/session-browser-esc.patch
          ../../patches/lucinate/hermes-abort.patch
          ../../patches/lucinate/history-truncation.patch
          ../../patches/lucinate/openclaw-approvals.patch
          ../../patches/lucinate/openclaw-permission-modes.patch
          ../../patches/lucinate/slash-commands.patch
          ../../patches/lucinate/openclaw-questions.patch
          ../../patches/lucinate/attachments.patch
          ../../patches/lucinate/openclaw-live-updates.patch
          ../../patches/lucinate/tool-output.patch
          ../../patches/lucinate/hermes-asks.patch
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
