# Repository structure

Keep feature-specific configuration, source, and assets with the owning capability, regardless of language or installation destination. Standalone repository and operational commands belong in `scripts/`; a helper used by both a graphical interface and a CLI remains with their shared capability. Use `lib/` for genuinely shared Nix functions.

Use a single file for a self-contained implementation and a directory for associated source, assets, or distinct components. Keep small commands inline when native options express them directly.

Register semantic scopes in their owning hierarchy and package overlays in the central registry. Use native imports for ordinary modules. The flake exposes existing executable interfaces; alternate flake entry points reuse its locked source and policy.
