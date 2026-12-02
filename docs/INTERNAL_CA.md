# Remote Tunnel internal CA

Remote Tunnel has its own small certificate authority. It issues the certificates that Agent Tunnel
connectors and the tunnel service use for mutual TLS, and the console SSH CA signs the short-lived SSH
certificates for target and bastion logins ([REMOTE_TUNNEL.md](REMOTE_TUNNEL.md#ssh-certificates-console-ssh-ca)).
Nothing else trusts it.

## Hierarchy

| Certificate | Key | Lifetime | Use |
|---|---|---|---|
| Root | ECDSA P-384 | 10 years | Signs the intermediate only. Its SHA-256 fingerprint is part of every enrollment token. |
| Intermediate | ECDSA P-256 | 2 years | Signs connector and tunnel service certificates |
| Connector | ECDSA P-256, made on the connector | 24 hours to 7 days (profile setting, default 24 hours) | Client certificate, CN = connector UUID |
| Tunnel service | ECDSA P-256 | 1 year | Server certificate for `TUNNEL_PUBLIC_NAMES`, handed out with the chain (leaf + intermediate + root) |

The CA is created on first use. Its keys are stored in the console database, encrypted with the app key
(`APP_KEY`).

**Backups.** Database backups contain the CA keys, still encrypted with `APP_KEY`, like every other secret
of the console. A restore on the same console (same `APP_KEY`) brings the CA back, and connectors keep
working. Turn on backup encryption (Backup & Restore → Encryption) for a second layer. Anyone with both an
unencrypted backup and the `APP_KEY` could sign connector certificates. Every issued certificate is recorded
(serial, kind, subject, validity, revocation).

## Signing rules

The CA signs a certificate request only when all of these are true:
- its key is EC P-256 or P-384;
- the signature verifies;
- the CN is the expected connector UUID;
- the request comes through an enrollment or renewal that the console accepted.

The CA ignores any extensions in the request. It sets key usage and extended key usage itself (client auth
for connectors, server auth for the tunnel service).

## Revocation

**Revoke** on a connector marks its certificate revoked. The tunnel service fetches the list of revoked,
unexpired serials every 30 seconds and refuses them during the handshake; a revoked connector is also
dropped at once. Renewal revokes the previous serial with the reason "superseded".

## Status

Administrators see the CA status (certificates, expiry, fingerprint) on the Remote Tunnel page. Expiry
notifications go out 30, 7 and 1 days before, and on the day.
