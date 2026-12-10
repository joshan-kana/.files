# Validation

Validation covers the effective configuration and behavior on affected platforms.

## Baseline

Run the baseline on the final pull request revision. Local checks use no remote builders; CI can use the configured fleet builders.

```sh
nix fmt -- --ci
git diff --check origin/main...HEAD
nix flake check --option builders ''
nix flake check --no-build --all-systems --option builders ''
```

For uncommitted edits, also check the working tree and index. Run the formatter in check mode after fixes. Tooling changes must preserve formatter coverage, exclusions, and idempotence.

For manual changes, build `docs-source` and `docs`, verify links and navigation, and inspect rendered pages.

Cross-system evaluation must not require foreign-architecture builds. Perform additional platform-specific builds and runtime checks separately.

## Evidence by change type

- **Behavior-preserving refactor:** compare evaluated configurations and relevant system derivations before and after.
- **Package change:** evaluate consumers, build on relevant architectures, and test execution or patch behavior where necessary.
- **Service change:** inspect effective units, dependencies, credentials, ownership, network exposure, and startup behavior.
- **Desktop change:** validate rendered appearance, focus, keyboard and pointer input, motion, responsiveness, labeling, and accessibility.
- **Security/network change:** verify listener bindings, firewall rules, authentication, and reachable paths.
- **Storage change:** verify data preservation, permissions, backup coverage, and recovery.

An unexpected derivation change warrants investigation. A matching derivation is useful evidence of preservation, but does not establish every runtime property.

## Tests and reporting

Automated tests must reliably pass correct behavior and fail the regression they cover. No automated coverage is preferable to an unreliable test or one that passes broken behavior. Repair or remove such tests; use inspection, evaluation, builds, or live validation where a dependable automated test is impractical. Formatting and linting remain separate, mandatory checks.

Exercise production interfaces with independently specified expected results. Verify new regression tests against the defect as well as the corrected implementation. Use observable completion rather than fixed sleeps, repeat checks when timing or concurrency could affect results, and do not report skipped cases as passes.

Use synthetic fixtures independent of the current repository state and personal preferences. Vary relevant names, paths, applications, and values, including non-default settings; use a fixed seed when randomizing. Fleet integration checks derive targets and expected inputs from their authoritative configuration, independently of the output under test. Exact values are appropriate for deliberate contracts, safety requirements, and fixture inputs, not incidental defaults or implementation details.

Keep deterministic, self-contained checks in the flake. Reuse existing test infrastructure and keep live hardware or service validation separate.

For shared scope changes, check both enabled and disabled configurations and dependent scopes. Exercise non-default values when changing shared policy or its consumers. Derive fleet-wide validation targets from configuration outputs; use explicit host fixtures only for host-specific requirements.

Report which evaluations, builds, and live tests actually passed. A merged change, a successful build, and a successful deployment are distinct outcomes.
