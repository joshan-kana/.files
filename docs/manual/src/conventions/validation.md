# Validation

Validation establishes the effective configuration and behavior on affected platforms. Evaluation, builds, and runtime tests provide different evidence; matching derivations alone do not establish behavioral equivalence. The flake and CI own the automated check definitions.

## Behavioral tests

Automated tests must reliably pass correct behavior and fail the regressions they cover. No automated coverage is preferable to a test that passes broken behavior or intermittently fails correct behavior. Formatting and linting remain mandatory, independent checks.

Test production interfaces against independently defined expectations. Synthetic fixtures must not depend on the current fleet, applications, defaults, or personal preferences; exercise non-default and disabled configurations where relevant. Fleet integration tests derive their targets from authoritative configuration, but expected behavior must not be copied from the output under test. Exact values remain appropriate for deliberate contracts and fixture inputs.

Regression tests must distinguish the defect from its correction. Use observable completion rather than fixed delays for timing-sensitive behavior. Keep automated checks deterministic and self-contained; behavior that cannot be tested reliably belongs in targeted builds, inspection, or live validation instead.
