# Semantic scopes

## Scope ownership

Keep native service options, packages, permissions, networking, and runtime settings together under their semantic owner. Shared behavior belongs in shared scopes; genuinely host-specific behavior belongs to the corresponding host scope.

Use `my.scopes.<path>.enable` to control scope inclusion. A disabled parent excludes its descendants. Native service enablement remains inside the owning scope. Resolved enablement describes scope selection; platform conditions still determine which native definitions apply.

Use the `home = _: { ... };` boundary for Home Manager configuration within the same capability. Put native definitions with configuration-dependent attribute names inside explicit `config` so the semantic scope structure can be inspected without forcing the configuration.

## Composition and profiles

Profiles in `profiles/` compose shared capabilities and their defaults. Hosts select profiles and supply hardware and local differences. Use `editScope` for existing scopes and their child scopes, and `extendScope` for new children. Edits merge inherited attribute sets and Home Manager module contributions. Replacing a list replaces its inherited contents; merge lists explicitly when adding elements.

Register upstream module schemas through the shared native module interface for the applicable evaluator. Keep schema availability independent of optional functionality that refers to those options. Enable functionality in its semantic scope.

## Cross-scope configuration

Distinguish three responsibilities: the **policy owner** chooses a value, the **consumer** implements its runtime behavior, and the **host** supplies genuine local exceptions. A shared theme, for example, owns application color and font mappings; the application retains its controls and functional integrations.

Declare `scopeEdits` at the policy owner and target the existing consumer scope. Disabling an optional policy scope must not disable unrelated consumers or leave references to configuration artifacts that policy no longer generates.

Declare typed policy as native module options on the scope that owns it. Keep those declarations in the owning scope module rather than in a shared options file. Profiles inherit a common scope tree and disable optional capabilities by default; scopes that target one operating system use platform guards so hosts on other platforms do not evaluate them. Values consumed by hosts that do not evaluate the owning scope belong in the shared options module instead.
