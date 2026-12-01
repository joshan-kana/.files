{
  inputs,
  lib,
  system,
  ...
}:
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
        hermes-agent = upstream // {
          # The upstream service module imports Hermes settings through hermesVenv.
          hermesVenv = final.writeShellScriptBin "python3" ''
            export PYTHONPATH=${upstream.unwrapped}/${upstream.unwrapped.python.sitePackages}''${PYTHONPATH:+:$PYTHONPATH}
            exec ${upstream.pythonEnv}/bin/python3 "$@"
          '';
        };
      }
    )
  ];
}
