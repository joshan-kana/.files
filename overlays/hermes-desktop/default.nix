{
  inputs,
  lib,
  ...
}:
{
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        system = prev.stdenv.hostPlatform.system;
      in
      lib.optionalAttrs (builtins.hasAttr system inputs.llm-agents.packages) {
        hermes-desktop = inputs.llm-agents.packages.${system}.hermes-desktop;
      }
    )
  ];
}
