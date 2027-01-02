# Haven

Haven provides a private, account-aware interface for everyday home controls, media activity, and launching household applications. Home Assistant and the media managers remain authoritative for their own state and permissions.

## Service and storage

The NixOS module owns the application package, restricted systemd service, private ingress, certificate credentials, and writable state directory. The application runs under a dedicated unprivileged account and listens on loopback behind Nginx.

The state directory is supplied through `DASHBOARD_DATA_DIR`. It contains:

- `users.json`: local account configuration, password hashes, personal dashboard preferences, and encrypted upstream credentials.
- `master.key`: the encryption key needed to recover those upstream credentials.
- `setup-token`: a one-time first-run enrollment token, removed after the administrator account is created.

Preserve the state directory and the master key together. Restoring `users.json` without its matching `master.key` makes saved integration credentials unreadable. Do not place any of these files in the Nix store, Git, logs, or shared artifacts.

## First-run enrollment

On first launch, Haven creates a one-time setup token in its protected state directory. A server administrator reads that file locally and enters the token and a new administrator password into the first-run page over the private HTTPS endpoint. The token is consumed once the account is created.

Administrators can create, disable, and manage individual Haven accounts and page permissions. Each person connects their own Home Assistant, Sonarr, and Radarr credentials in Settings. Credentials are encrypted server-side, never sent back to browsers, and do not grant greater access than the corresponding upstream account.

## Application shortcuts

The NixOS service passes the enabled application URLs and upstream addresses into Haven from the evaluated service configuration. Haven only lists those enabled applications that the signed-in account is permitted to access; a disabled service is not offered as a launcher. The application retains known integration names and categories rather than probing private interfaces.

Each account can pin applications in the launcher. Pinned applications appear first on the Applications page and in the Overview, followed by frequently opened applications. Launch counts and pinned application IDs are persisted alongside that account's other preferences and are not shared with other accounts.

## Live updates

Home Assistant supplies state snapshots, state changes, and registry updates via an authenticated WebSocket subscription. Haven reconstructs entity state and exposes permission-filtered events to connected browsers.

Sonarr and Radarr use authenticated SignalR connections. The initial queue is read after subscription establishment, and subsequent notifications trigger coalesced targeted queue reads. There are no recurring background state-fetch intervals.

Upstream connections are shared among active browser tabs for the **same Haven account, session version, service, and encrypted credential**. Another account always uses its own upstream authorization. A closed or revoked session cannot continue receiving events. The final subscriber closes the shared upstream connection.

If an integration is offline, Haven displays its connection state and reconnects with a fresh snapshot. Where a source does not support push notifications, the interface must label explicitly retrieved data rather than presenting it as live.

## Interaction and visual language

Haven's visual surfaces are driven by the authorised entity and registry data, not by fixed rooms, devices, models, or installations. Room names, device associations, sensor names and units, capabilities, availability, application destinations and personal ordering are resolved at runtime.

- Room browsing and personal quick controls are the primary workflow. Media activity and applications use distinct layouts within the same typography, spacing, focus, and state-colour system.
- Simple devices expose their supported direct action, while multi-feature devices provide controls appropriate to their domains and a detailed view for secondary capabilities.
- Device details place immediate controls before readouts, preserve long and repeated entity names without clipping, and keep room assignment in a secondary disclosure. Sensor numbers respect configured display precision, otherwise use compact presentation precision while retaining the raw values in hover details.
- Fan steps, light ranges and colours, climate targets, cover actions, and sensor readings use Home Assistant's capability and attribute metadata. Unsupported actions are omitted rather than rendered inert.
- A live event updates the affected control without rebuilding the navigation or unrelated device surfaces. Focus and keyboard/pointer parity are preserved.
- On mobile, the navigation and controls remain reachable with one hand, respecting the account's handedness preference and safe-area insets. Reduced-motion settings are honoured.

The synthetic browser suite includes a second household with different room names, climate equipment, covers, switches, lights, scenes, sensors and media players. Run it with `HAVEN_SMOKE_FIXTURE=capabilities` to verify the interface remains device-agnostic; `HAVEN_SMOKE_STRESS=1` exercises hundreds of independent virtual controls. These tests do not send commands to real devices.

## Recovery and validation

A manual password reset requires stopping the Haven service, invoking the packaged `home-dashboard reset-password` command as the service owner with the replacement password on standard input, and restarting the service. Password-reset operations revoke existing sessions through the account version.

Restoration of an application-state backup should occur with Haven stopped and the previous state preserved until the restored instance has been validated. NixOS generation rollback and restoration of mutable account data are separate operations.

Relevant checks include the Go test suite and race detector, the repository's Nix quality and package checks, and the automated browser simulator in `tests/browser-smoke.mjs`. The simulator uses synthetic entities and media events; it does not operate real devices. Use a current Node.js runtime and Chromium or Chrome. `CHROME_BIN` can specify the browser executable.

Validate the deployed HTTPS event stream separately from the local simulator, because reverse-proxy buffering and authentication can affect streaming even when unit tests pass.
