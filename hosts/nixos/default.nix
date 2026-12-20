{
  extendScope,
  lib,
  moduleRegistry,
  pkgs,
  ...
}:

lib.recursiveUpdate (import ../../profiles/workstation.nix { inherit lib moduleRegistry; }) {
  my.rebuild.flags = "--impure";

  hardware = import ./hardware.nix;

  boot.kernelPackages = pkgs.linuxPackages_latest;

  cli = extendScope moduleRegistry.cli {
    nvtop = _: {
      home = _: {
        home.packages = [ pkgs.nvtop ];
      };
    };

    intelGpuTools = _: {
      home = _: {
        home.packages = [ pkgs.intel-gpu-tools ];
      };
    };
  };
}
