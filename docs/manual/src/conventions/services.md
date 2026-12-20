# Services

The owning application scope controls service lifecycle, identities, permissions, storage, dependencies, credential delivery, network exposure, and backup coverage.

## Lifecycle

Prefer an existing native service module when it supports the required behavior. Otherwise choose the simplest reliable supported execution mechanism, including containers where appropriate.

Missing required runtime prerequisites must cause a clear failure. Optional integrations may be gated on their own optional dependencies; credential handling follows [networking and security](networking-and-security.md).

Keep scheduling and dependency supervision in the native service manager when available. Use native units, timers, paths, and readiness dependencies instead of script-managed background supervisors. Prefer event-driven signals to redundant periodic checks; bound retries when a required external service can appear after startup.

## State and permissions

Prefer declarative service users/groups, systemd-managed directories, and tmpfiles to repeated imperative startup repairs. Use named service identities for persistent host data. Retain numeric IDs where required by an external runtime or image. Account for persistent identity databases in recovery when identities depend on them.

## Shared values and endpoints

Give each shared value one canonical declaration. When a service value belongs to a semantic scope's public policy, declare a typed native option in the owning module and map it into the upstream service option where one exists; derive listen addresses, firewall rules, generated URLs, topics, and consumer settings from that owner option instead of repeating host names, ports, or URL strings. When an upstream option already owns the value and no owner-scoped policy or override is needed, derive dependent values directly from that upstream option. Upstream options are opportunistic, not a requirement of the convention.

Derive URLs from the scheme, shared host identity, and canonical port. Keep a full URL option as an explicit override for a proxy or external address that genuinely differs from the listener. A host assignment to a shared option is a deliberate local divergence; fleet-wide changes belong in shared configuration and do not propagate backward through host overrides.

Consumers on the same evaluator read the owning native option directly. A consumer host that does not evaluate the owning scope needs a concrete shared declaration module imported by every participating host; keep the owner-mirrored option path and leave service implementation in the owning scope. Do not move app-specific options into the shared options module or import a service scope on a client solely to obtain its schema. Use `scopeEdits` when a policy owner must translate a value into heterogeneous consumer interfaces rather than expose one shared scalar.

System and integrated Home Manager consumers read system values through `osConfig`; standalone Home Manager needs its own shared declaration or explicit input. Keep service-internal constants local when no other scope, host, or policy needs them, and avoid a generic endpoint registry or helper until repeated concrete services justify it.

Keep mutable application records and business state in the application's supported interface instead of reproducing them as Nix configuration.
