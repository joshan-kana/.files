# Desktop and appearance

## Boundaries

- Application scopes own installation, profiles, functional settings, and application-specific integrations.
- The theme scope owns common colors, typography, assets, and visual choices, including an application's appearance when that policy is shared.
- Desktop and compositor scopes own sessions, window management, focus, keybindings, and other desktop behavior.
- Desktop-independent graphical applications belong to the desktop application scope, regardless of their display protocol. Package modifications belong in [overlays](packages.md).

Apply shared appearance through `scopeEdits` at the theme scope. Keep platform-specific visuals within the platforms that support them. Avoid installing or enabling an application through competing scopes.

## Native integration and runtime ownership

Prefer established XDG/freedesktop, desktop-environment, and application APIs for notifications, media, networking, Bluetooth, clipboard, portals, session state, and calendar integration. Desktop frontends display and control state owned by native services. Custom bridges supply capabilities absent from supported native interfaces.

Prefer event-driven updates and on-demand queries over unconditional polling, duplicate background processes, or custom caches of authoritative external state. Handle late-starting and restarting services, timeouts, and offline cases without blocking the desktop or eagerly starting expensive work in inactive views.

## Theme isolation

Prefer runtime theme assets and native user configuration to build-time modifications of libraries or applications. Theme variants should not change unrelated package derivations; only modify package inputs when the appearance requires it. Compare affected package derivations across theme variants when changing theme integration.

## Defaults and behavior

Prefer native application modules and defaults. Application scopes retain profile, session integration, and enablement declarations.

Reusable application choices belong to shared policy inputs; shortcuts and integrations should consume those inputs rather than hard-code an executable.

Share interaction primitives and actions with a common behavioral contract. Keep widget-specific presentation and behavior in the owning widget.

## Verification

Validate graphical changes on representative target clients: rendered appearance, focus, keyboard and pointer interaction, motion, responsiveness, labeling and accessibility. See [validation](validation.md).
