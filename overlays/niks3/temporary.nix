# Temporary downstream patch for the opt-in upstream cache filter
# (https://github.com/Mic92/niks3/pull/761). Remove this overlay, its import,
# and patches/niks3 once the pinned niks3 input includes the PR.
{ inputs }:
_final: prev:
let
  packages = inputs.niks3.packages.${prev.stdenv.hostPlatform.system};
  clientPatch = ../../patches/niks3/upstream-cache-filter-client.patch;
  serverPatch = ../../patches/niks3/upstream-cache-filter-server.patch;
  patched =
    pkg: patch:
    pkg.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [ patch ];
      passthru = (old.passthru or { }) // {
        autoUpdate = false;
      };
    });
in
{
  niks3 = patched packages.niks3 clientPatch;
  niks3-hook = patched packages.niks3-hook clientPatch;
  niks3-server = patched packages.niks3-server serverPatch;
}
