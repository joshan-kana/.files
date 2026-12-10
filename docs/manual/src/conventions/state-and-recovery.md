# State and recovery

Persistent data requires defined storage, ownership, backup coverage, and a tested restoration path.

## Storage ownership

Use the owning host's shared storage policy for application state and large data. An application scope declares its required paths, permissions, and backup participation; the storage scope owns filesystems and mounts.

Derive application paths from shared storage policy. Use declarative state directories and identities, and include identity databases needed to restore permissions.

## Recovery boundaries

Keep configuration rollback, application-state restoration, filesystem snapshots, and encrypted offsite backups separate. None alone substitutes for a complete recovery plan.

Protect encrypted recovery material and verify backup coverage against actual persistent paths, including volumes and bind mounts.

## Changes to persistent data

Repository-owned migrations are explicit, one-time operational tasks. Do not embed migration code, legacy-state conversion, or transitional cleanup in declarative configuration, activation scripts, service startup, or retained migration scripts. Declare only the intended final state; perform the migration manually on affected hosts as part of the change. Use application-native schema migrations where required by the application.

Inspect mounted paths, service ownership, backup state, and recovery options before a migration. Configuration refactors preserve existing data. Data migrations require an explicit recovery plan.

When state moves, test ownership, application startup and restoration. Use the applicable host's recovery runbooks for procedures and the [backup policy](https://github.com/joshan-kana/infrastructure-docs/blob/main/docs/NIXOS_SERVER_BACKUPS.md) for overarching recovery requirements.
