# Temporary: matrix.org MAS access tokens expire after ~4h and Hermes 1.1.2 stops
# syncing on M_UNKNOWN_TOKEN. Remove this overlay, its import, and
# patches/hermes-agent once upstream refreshes them itself. Update the pinned
# source and derived hashes together when reverifying the patch.
{ inputs, withHermesVenv }:
final: prev:
let
  system = prev.stdenv.hostPlatform.system;
  version = "1.1.2";
  rev = "d8778557d325ba4ad5c7da02ec9717c7e7b72e66";
  frontendPnpmDepsHash = "sha256-M4R9vVPjg1u3WxUlVFM89jROUk1JlDNVt/nmpdh6s8w=";
  llmAgentsPkgs = inputs.llm-agents.inputs.nixpkgs.legacyPackages.${system};
  upstream = inputs.llm-agents.packages.${system}.hermes-agent;
  unwrappedBase = upstream.unwrapped;
  frontend = unwrappedBase.passthru.hermes-frontend;
  src = llmAgentsPkgs.fetchFromGitHub {
    owner = "NousResearch";
    repo = "hermes-agent";
    tag = "v${version}";
    hash = "sha256-XCBqNsk+4Y9HlsLNSWeb9/q1qowRrdt6BlAjhZlBXZU=";
  };
  pinnedFrontend = frontend.overrideAttrs (old: {
    inherit version;
    inherit src;
    pnpmDeps = old.pnpmDeps.override {
      inherit src;
      hash = frontendPnpmDepsHash;
    };
  });
  oldFrontendPath = "${frontend}";
  newFrontendPath = "${pinnedFrontend}";
  swapFrontend = value: builtins.replaceStrings [ oldFrontendPath ] [ newFrontendPath ] value;
  swapFrontendArgs = args: map (arg: if builtins.isString arg then swapFrontend arg else arg) args;
  stampProbe = builtins.fromJSON (
    builtins.unsafeDiscardStringContext (unwrappedBase.passthru.mkInstallStamp [ "probe" ]).text
  );
  oldStampBase = builtins.removeAttrs stampProbe [ "pythonPath" ];
  newStampBase = oldStampBase // {
    baseVersion = version;
    displayVersion = version;
    commit = rev;
    pmRuntime = "${unwrappedBase.passthru.pmRuntime}";
  };
  oldStampJson = builtins.unsafeDiscardStringContext (builtins.toJSON oldStampBase);
  newStampJson = builtins.toJSON newStampBase;
  pinnedUnwrapped = unwrappedBase.overrideAttrs (old: {
    inherit version;
    inherit src;
    patches = (old.patches or [ ]) ++ [ ../../patches/hermes-agent/matrix-mas-token-refresh.patch ];
    postInstall = builtins.replaceStrings [ oldStampJson ] [ newStampJson ] old.postInstall;
    makeWrapperArgs = swapFrontendArgs old.makeWrapperArgs;
    postInstallCheck = swapFrontend old.postInstallCheck;
    passthru = (old.passthru or { }) // {
      inherit version;
      hermes-frontend = pinnedFrontend;
      wrapperArgs = args: swapFrontendArgs (old.passthru.wrapperArgs args);
      mkInstallStamp =
        pythonPath:
        llmAgentsPkgs.writeText "install-stamp.json" (
          builtins.toJSON (newStampBase // { inherit pythonPath; })
        );
    };
  });
  patched = upstream.override { hermes-agent-unwrapped = pinnedUnwrapped; };
in
{
  hermes-agent = withHermesVenv final (
    patched
    // {
      passthru = (patched.passthru or { }) // {
        autoUpdate = false;
        updateFilename = "overlays/hermes-agent/temporary.nix";
        updateUrl = "https://github.com/NousResearch/hermes-agent";
        updateGithubReleases = true;
        updateRegex = "^v([0-9]+\\.[0-9]+\\.[0-9]+)$";
        updateScript = null;
      };
    }
  );
}
