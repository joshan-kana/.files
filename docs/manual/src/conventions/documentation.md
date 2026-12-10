# Documentation

Runbooks and conventions live under `docs/manual/src/`; navigation is assembled by `docs/default.nix`. Generated reference pages and build outputs are not committed, while inputs required to generate them remain tracked.

Inventories, paths, defaults, and other mutable configuration facts come from their authoritative definitions rather than manually maintained copies. Illustrative examples use independent names and values instead of current fleet settings or personal preferences. Operational host-specific facts belong in generated references or the relevant runbook.
