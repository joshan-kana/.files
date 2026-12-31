# Roaming DNS

This Technitium DNS app post-processes the responses for explicitly configured roaming hosts. DHCP continues assigning addresses and maintaining native A records. The post-processor is necessary because those records take priority over Technitium APP records.

A background poll resolves each host's current DHCP A record, checks its LAN TCP endpoint, and resolves the configured fallback FQDN. This can be a Tailscale name today or a different private-network provider later. DNS queries never perform network health checks. Healthy local queries retain the DHCP address; healthy remote AAAA queries retain Technitium's existing DNS64 mapping, and healthy remote IPv4 queries receive NODATA so clients use the 4via6 AAAA mapping instead of the fallback identity, which is offline while the host is on the LAN. Queries originating at the configured `remoteDnsSource` address are treated as remote because they are indistinguishable from 4via6 traffic; local clients should use AdGuard rather than bypassing it. When the LAN endpoint fails, both local and remote queries use the fallback DNS target; an absent fallback AAAA produces NODATA so clients can use its A record.

**Client DNS behavior:** LAN clients using AdGuard retain the healthy DHCP address. Remote clients receive no A answer while the LAN endpoint is healthy and use the DNS64 4via6 mapping for AAAA; the fallback FQDN addresses answer when the LAN endpoint fails. Tailscale DNS can forward a device's home-network requests through that same remote path, hiding its physical location from Technitium. On the home LAN, turn off the ordinary Tailscale **Use Tailscale DNS settings** preference (`tailscale set --accept-dns=false`) so the device uses AdGuard; restore it when away (`tailscale set --accept-dns=true`) to resolve private names through the tailnet. These settings do not disconnect the Tailscale tunnel. The preference does not automatically follow network changes, and no client-side agent or host-specific Nix configuration is installed. A roaming client must use the appropriate built-in DNS preference for its current network.

Rewritten answers use the configured `answerTtl` to keep transitions responsive. A DNS lookup that cannot reach either endpoint fails rather than returning a stale, potentially reassigned LAN address. TCP health checks determine reachability, not host identity; SSH host-key verification still belongs to the SSH client.

## Ownership

The global package overlay builds this app against the selected Technitium package; the DNS server's `networking.dns` scope consumes it and installs the assembly and configuration immediately before Technitium starts. The consuming scope supplies `services.technitium-dns-server.roamingDns` settings, including LAN subnet, remote DNS source, polling interval, answer TTL and devices. The normal Technitium DHCP scope, leases, DNS zone, other apps, and remote-network routes remain application-managed. Adding a roaming host requires only its configured DHCP-managed DNS name, stable fallback DNS name, and health-check port.

## Verification

The isolated test harness is in `tests/technitium-roaming`. Use the repository's Nix-provided .NET SDK to compile and run it. It verifies LAN availability, address changes, fallback-network resolution, lease expiry, DNS64 preservation, overlapping remote IPv4, and unrelated hostnames.

For live tests, confirm Technitium loads `RoamingDns` without errors and query the ordinary LAN resolver and the remote 4via6 resolver for both A and AAAA while the target device is at home and away. Check a configured roaming hostname over SSH from the DNS server and via AdGuard from a LAN client. Repeat after DHCP renewal. Do not delete the DHCP-generated A record, change the roaming host's hostname, or turn off DHCP DNS updates.

On shutdown, the service removes only this Nix-managed app's DLL, dependency manifest, and configuration. A restart reinstalls them. Rolling back the Nix service therefore removes the extension while preserving every other Technitium app, lease, and zone.
