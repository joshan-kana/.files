{
  inputs,
  lib,
  system,
  ...
}:
let
  # The upstream service module imports Hermes settings through hermesVenv.
  withHermesVenv =
    final: package:
    package
    // {
      hermesVenv = final.writeShellScriptBin "python3" ''
        export PYTHONPATH=${package.unwrapped}/${package.unwrapped.python.sitePackages}''${PYTHONPATH:+:$PYTHONPATH}
        exec ${package.pythonEnv}/bin/python3 "$@"
      '';
    };
in
{
  imports = lib.optionals (lib.systems.elaborate system).isLinux [
    inputs.hermes-agent.nixosModules.default
  ];

  nixpkgs.overlays = [
    (
      final: _prev:
      let
        system = final.stdenv.hostPlatform.system;
        upstream = inputs.llm-agents.packages.${system}.hermes-agent;
      in
      {
        hermes-agent = withHermesVenv final upstream;
      }
    )
    (import ./temporary.nix { inherit inputs withHermesVenv; })
  ];
}
