# Networking and security

The infrastructure handbook defines the shared [networking](https://github.com/joshan-kana/infrastructure-docs/blob/main/docs/NETWORKING.md) and [secrets](https://github.com/joshan-kana/infrastructure-docs/blob/main/docs/SECRETS.md) policies.

A service scope owns its listener, authentication, firewall access, and credential consumption. Shared networking owns common VPN, DNS, routing, addresses, and trust policy. A container's internal listener is distinct from its host-published port.

Nix declares runtime credential consumption without reading secret contents during evaluation or builds. Required credentials cause an explicit runtime failure when missing; optional credentials gate only the corresponding feature. Use native file and credential interfaces rather than embedding secrets in generated arguments or store paths.
