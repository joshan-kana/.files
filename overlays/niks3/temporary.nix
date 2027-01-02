# Temporary downstream patch for the opt-in upstream cache filter
# (https://github.com/Mic92/niks3/pull/761). Remove this overlay, its import,
# and patches/niks3 once the pinned niks3 input includes the PR. Update the
# pinned source, vendor hashes and patches together when reverifying it.
{ inputs }:
_final: prev:
let
  system = prev.stdenv.hostPlatform.system;
  version = "1.20.0";
  rev = "b00774a189717bc82828c7e3074f3687002012ae";
  src = prev.fetchFromGitHub {
    owner = "Mic92";
    repo = "niks3";
    inherit rev;
    hash = "sha256-crvYmfXnuXsD6q9HBcihn21DgwlAYSzI+DBa/P3LM50=";
  };
  vendorHash = "sha256-XPBVN2BESA8IvRENWMO3QHZVHYp/z6lkXfYyXHHy/S0=";
  packages = inputs.niks3.packages.${system};
  clientPatch = ../../patches/niks3/upstream-cache-filter-client.patch;
  serverPatch = ../../patches/niks3/upstream-cache-filter-server.patch;
  patched =
    pkg: patch:
    pkg.overrideAttrs (old: {
      inherit version src vendorHash;
      patches = (old.patches or [ ]) ++ [ patch ];
      passthru = (old.passthru or { }) // {
        autoUpdate = false;
        updateFilename = "overlays/niks3/temporary.nix";
      };
    });
in
{
  niks3 = patched packages.niks3 clientPatch;
  niks3-hook = patched packages.niks3-hook clientPatch;
  niks3-server = patched packages.niks3-server serverPatch;
}
