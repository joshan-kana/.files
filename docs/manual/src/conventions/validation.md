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
- **Desktop change:** validate actual rendering, focus, input, performance, and accessibility.
- **Security/network change:** verify listener bindings, firewall rules, authentication, and reachable paths.
- **Storage change:** verify data preservation, permissions, backup coverage, and recovery.

An unexpected derivation change warrants investigation. A matching derivation is useful evidence of preservation, but does not establish every runtime property.

## Tests and reporting

Retain regression tests for plausible failures that existing checks do not reliably detect. Prioritize behavioral, security, data-integrity, recovery, and interface boundaries. Each test must distinguish correct behavior from the regression it covers. Repair or remove unreliable tests; use evaluation, builds, inspection, or live validation when a dependable automated check is impractical.

Exercise actual interfaces with independent fixtures. Keep deterministic, self-contained tests in flake checks and live service or hardware tests separate. Evaluate configured values at their source; assert exact values for protocols, safety constraints, and deliberate test inputs. Source assertions cover stable structural invariants only. Tests should survive behavior-preserving refactors and unrelated preference changes. Reuse existing test infrastructure.

For shared scope changes, check both enabled and disabled configurations and dependent scopes. Exercise non-default values when changing shared policy or its consumers. Derive fleet-wide validation targets from configuration outputs; use explicit host fixtures only for host-specific requirements.

Report which evaluations, builds, and live tests actually passed. A merged change, a successful build, and a successful deployment are distinct outcomes.
