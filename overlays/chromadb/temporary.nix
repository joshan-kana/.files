# Temporary: chromadb's conftest.py rewrites item._nodeid, which pytest 9 rejects,
# and its single-region disabled test names no longer match once that hook is removed.
# Upstream fix: https://github.com/NixOS/nixpkgs/commit/80d12c59f3.
# Remove this overlay and its registration once the locked nixpkgs includes that fix.
_final: prev: {
  python3Packages = prev.python3Packages.overrideScope (
    _final: super: {
      chromadb = super.chromadb.overridePythonAttrs (old: {
        patches = (old.patches or [ ]) ++ [
          ../../patches/chromadb/pytest-9-nodeid.patch
        ];
        disabledTests = map (
          t:
          {
            "chromadb/test/property/test_add_mcmr.py::test_add_small[single-region]" =
              "chromadb/test/property/test_add_mcmr.py::test_add_small";
            "chromadb/test/property/test_add_mcmr.py::test_add_medium[single-region]" =
              "chromadb/test/property/test_add_mcmr.py::test_add_medium";
            "chromadb/test/property/test_add_mcmr.py::test_add_large[single-region]" =
              "chromadb/test/property/test_add_mcmr.py::test_add_large";
          }
          .${t} or t
        ) (old.disabledTests or [ ]);
        passthru = (old.passthru or { }) // {
          autoUpdate = false;
        };
      });
    }
  );
}
