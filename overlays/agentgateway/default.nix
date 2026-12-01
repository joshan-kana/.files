_: {
  nixpkgs.overlays = [
    (
      final: prev:
      prev.lib.optionalAttrs
        (
          prev.stdenv.hostPlatform.isDarwin
          || builtins.elem prev.stdenv.hostPlatform.system [
            "aarch64-linux"
            "x86_64-linux"
          ]
        )
        {
          agentgateway = final.callPackage (
            {
              stdenvNoCC,
              lib,
              fetchurl,
            }:
            let
              version = "1.8.0";
              hashes = {
                aarch64-darwin = "sha256-Bue6p5PQdILpfhe6oiVZWy8ogDdK0oJ10JVbL4Ts4Xs=";
                aarch64-linux = "sha256-p5fY1091NrqTs2IiCOToaPeS81mZyeH6fKSvCfq5HkI=";
                x86_64-linux = "sha256-nxD1Ohs3ame9zZzXsEV9Ju/G8KvYzBCLgIK6ppbdZA4=";
              };
              system = stdenvNoCC.hostPlatform.system;
              asset =
                {
                  aarch64-darwin = "darwin-arm64";
                  aarch64-linux = "linux-arm64";
                  x86_64-linux = "linux-amd64";
                }
                .${system} or (throw "Unsupported AgentGateway platform: ${system}");
            in
            stdenvNoCC.mkDerivation {
              pname = "agentgateway";
              inherit version;
              src = fetchurl {
                url = "https://github.com/agentgateway/agentgateway/releases/download/v${version}/agentgateway-${asset}";
                hash = hashes.${system};
              };
              dontUnpack = true;
              passthru.autoUpdate = true;
              passthru.updateGroup = "agentgateway";
              installPhase = ''
                runHook preInstall
                mkdir -p "$out/bin"
                install -m755 "$src" "$out/bin/agentgateway"
                runHook postInstall
              '';
              meta = {
                description = "Agent connectivity for any agent, framework, or environment";
                homepage = "https://agentgateway.dev";
                license = lib.licenses.asl20;
                mainProgram = "agentgateway";
                platforms = [
                  "aarch64-darwin"
                  "aarch64-linux"
                  "x86_64-linux"
                ];
              };
            }
          ) { };
        }
    )
  ];
}
