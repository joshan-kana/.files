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
              version = "1.9.0";
              hashes = {
                aarch64-darwin = "sha256-I7HmoHyYSrbxs90d3FH9FAg5mLnAjzbAWSJeV/RXyio=";
                aarch64-linux = "sha256-fusq5c03PgGgHez/g3IZEBHOy96RNLYzJaQyRrakKoo=";
                x86_64-linux = "sha256-cRbL8AlfFC7TxhSuqA+2c4yRcJcDgoL8MLDjBlTXxyw=";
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
