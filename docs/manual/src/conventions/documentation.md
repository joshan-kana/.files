# Documentation

Maintain runbooks and conventions under `docs/manual/src/`; navigation is assembled in `docs/default.nix`. Keep generated reference pages and build outputs out of Git. Track generated inputs only when required by the implementation.

Derive inventories, paths, defaults, and other mutable configuration facts from their authoritative definitions. Use independent, illustrative names and values in examples rather than assuming the current fleet, installed applications, or personal preferences. Exact host settings belong in generated reference or host-specific runbooks where they are operationally necessary.

Document behavior, decisions, and rationale rather than the requests or discussions that produced them. Keep change history in Git and pull requests. Link to the infrastructure handbook for cross-project policy.
