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
        # matrix.org's MAS access tokens expire after ~4h and Hermes 1.1.2 stops
        # syncing on M_UNKNOWN_TOKEN. Drop this once upstream refreshes them itself.
        unwrapped = upstream.unwrapped.overrideAttrs (old: {
          patches = (old.patches or [ ]) ++ [ ../../patches/hermes-agent/matrix-mas-token-refresh.patch ];
        });
        patched = upstream.override { hermes-agent-unwrapped = unwrapped; };
      in
      {
        hermes-agent = patched // {
          # The upstream service module imports Hermes settings through hermesVenv.
          hermesVenv = final.writeShellScriptBin "python3" ''
            export PYTHONPATH=${unwrapped}/${unwrapped.python.sitePackages}''${PYTHONPATH:+:$PYTHONPATH}
            exec ${patched.pythonEnv}/bin/python3 "$@"
          '';
        };
      }
    )
  ];
}
