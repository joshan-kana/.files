# State and recovery

Application scopes declare their persistent paths, identities, permissions, and backup participation. The storage scope owns filesystems and mounts. Paths derive from the shared host storage policy, including account-state requirements needed to restore ownership.

## Persistent data changes

Repository-owned data migrations are one-time operations performed manually on affected hosts. Declarative configuration describes the final state; runtime and activation code must not retain migration scripts, legacy-format readers, or transitional cleanup. Application-native schema migrations remain the application's responsibility.

Configuration refactors preserve existing data. A data migration requires a recoverable source and a way to verify the restored application state. Recovery procedures belong in the host runbooks, with shared backup policy in the [infrastructure handbook](https://github.com/joshan-kana/infrastructure-docs/blob/main/docs/NIXOS_SERVER_BACKUPS.md).
