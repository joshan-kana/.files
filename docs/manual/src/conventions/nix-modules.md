# Nix modules

Prefer readable native NixOS, nix-darwin, and Home Manager definitions over custom wrappers that merely rename native options.

## Source layout

Keep nonempty semantic module bodies and Home Manager branches multiline. Separate distinct configuration groups with a blank line, without padding the beginning or end of an expression or the boundary before `in`. Compact literal data is appropriate when it remains readable. Leave generated source in its generator's format.

## Defaults and expressions

- Rely on native defaults when their behavior is suitable; verify effective values before removing explicit assignments.
- Extract a binding when it removes meaningful duplication, clarifies an expression, or names policy. Keep simple expressions inline.
- Derive repeated configurable values from one owner rather than copying constants across modules.
- Comments explain constraints and rationale that the expression itself does not convey.
- Preserve the shared module's behavior when adding host-specific overrides.

## Scope and module boundaries

Share module-shaped native configuration between evaluators when their option paths and schemas agree. When they differ, share the underlying values and map them to each native interface. Keep the Home Manager evaluator boundary described in [semantic scopes](semantic-scopes.md).

Generate configuration for separate runtime processes from the owning Nix options. Keep ephemeral UI state and application-managed data outside the declarative option interface.

Distinguish enforced declarative policy from defaults for runtime-adjustable preferences. Where runtime adjustment is supported, a persisted user preference takes precedence over the configured default until reset; explicitly enforced policy takes precedence over both. Live service state remains with its owning service. Use native preference mechanisms where available rather than a competing persistence layer.

## Conditionals

Omit optional attributes with `lib.optionalAttrs` and list elements with `lib.optionals`. Use `lib.mkIf` only for conditional definitions of options supported by the evaluator; unsupported namespaces must be excluded before evaluation. Ordinary value selection uses `if … then … else`.

## Precedence and checks

Use `lib.mkDefault` for overridable defaults and `lib.mkForce` for intentional priority overrides. Keep host exceptions local.
