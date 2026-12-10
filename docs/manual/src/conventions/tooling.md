# Tooling

## Formatting and linting

Formatting and linting have one authoritative configuration in the flake. Each file type has one formatter; linters may apply complementary fixes, but must not compete with the formatter. Formatting is stable across repeated runs.

Use native file extensions and language-tool source discovery. When a runtime requires an extensionless filename, keep the source identifiable to language tools and install it under the required destination name, rather than maintaining per-file source allowlists.

Python docstrings follow PEP 257 through Ruff's docstring rules; naming conventions are checked separately. The formatter owns line wrapping. Exceptions for external naming contracts or generated files are narrow and specific to the affected rule.

## Executable interfaces

Native modules, flake apps, and service units expose the same owned executable implementation. Reusable command builders are appropriate when several consumers share an interface. Executables declare their runtime dependencies and interpreter requirements rather than relying on an interactive shell environment.

Commands preserve observable CLI behavior, including exit status and help text. Cancellation and empty results are distinct from discovery or execution errors. Repeated execution must be safe; destructive operations have a clear reporting or dry-run boundary where applicable.
