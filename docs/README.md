# Guides

Guides for the AtGlance Management Console 3.0.0. Install, upgrade, rollback, overlays, registry choice and
troubleshooting are in [INSTALLATION-UPDATE.md](../INSTALLATION-UPDATE.md); what changed in each release is in
[CHANGELOG.md](../CHANGELOG.md).

## Licence and access

| Guide | What it covers |
|---|---|
| [LICENSING.md](LICENSING.md) | Licence keys and files, the optional licence step, read-only mode, limits, free and premium features, licence errors |
| [custom-domain.md](custom-domain.md) | Your own domain with HTTPS: the built-in proxy, a proxy in front of port 8000 (nginx, aaPanel), load balancers |
| [api-gateway.md](api-gateway.md) | The API gateway on port 8002: what goes through it, client IPs, errors |
| [web-console.md](web-console.md) | Branding and public pages, the Plugins tab, users, service types |
| [sso.md](sso.md) | SSO login with OpenID Connect providers and GitHub |

## Users, keys and notifications

| Guide | What it covers |
|---|---|
| [api-keys.md](api-keys.md) | Personal API keys (`atgla-`) |
| [service-accounts.md](service-accounts.md) | Service accounts and their keys (`atgsa-`) for servers and schedules |
| [workspace-settings.md](workspace-settings.md) | Workspaces: members, permissions, tags, vulnerability checks, backups, schedules |
| [notifications.md](notifications.md) | Notification channels, groups and events |
| [mcp.md](mcp.md) | The read-only MCP server for AI tools |
| [ai-claude-code.md](ai-claude-code.md) | 4.0.0 (upcoming): Claude Code (headless) as an AI Connect provider (`docker-compose.claude-code.yml`) |
| [ops-tools.md](ops-tools.md) | 4.0.0 (upcoming): Ops Tools for the super administrator: Database Manager, Logs, API Manager, Metrics Database (`docker-compose.ops-tools.yml`) |
| [security-scanner.md](security-scanner.md) | 4.0.0 (upcoming), premium: Security Scanner for clouds and servers, vulnerability data, alerts, OCSF export, AI analysis (`docker-compose.security-ai.yml`) |

## Agent Monitoring (premium)

| Guide | What it covers |
|---|---|
| [AGENT_MONITORING.md](AGENT_MONITORING.md) | Set-up (`docker-compose.agents.yml`), server and service monitoring, alerts, retention, removing old servers, updating agents, the plugin switch |
| [console-agents.md](console-agents.md) | The Servers screens, permissions and the agents API |

## Remote Tunnel (premium)

| Guide | What it covers |
|---|---|
| [REMOTE_TUNNEL.md](REMOTE_TUNNEL.md) | Overview: Sites, profiles, sessions, SSH certificates, recordings, permissions (`docker-compose.tunnel.yml`) |
| [HOPS.md](HOPS.md) | Bastion and proxy hops |
| [tunnel-setup-azure-aws.md](tunnel-setup-azure-aws.md) | Step by step: a bastion in Azure or AWS |
| [AGENT_TUNNEL.md](AGENT_TUNNEL.md) | Agent Tunnel connectors (`docker-compose.tunnel-connectors.yml`) |
| [PUBLISHED_GATEWAY.md](PUBLISHED_GATEWAY.md) | Publishing only the connector port through a firewall or DMZ |
| [REVERSE_TUNNEL.md](REVERSE_TUNNEL.md) | Reverse tunnel for hosts that cannot reach the console |
| [INTERNAL_CA.md](INTERNAL_CA.md) | The Remote Tunnel certificate authority |

## Storage and backups

| Guide | What it covers |
|---|---|
| [scheduled-backups.md](scheduled-backups.md) | Scheduled database and configuration backups, restore, moving a console |
| [STORAGE_TARGETS.md](STORAGE_TARGETS.md) | Storage targets, where configuration files are kept, migration |
| [GOOGLE_DRIVE.md](GOOGLE_DRIVE.md) | Google Drive backups (free) |
| [NFS_STORAGE.md](NFS_STORAGE.md) | NFS Storage (premium, `docker-compose.nfs.yml`) |
| [AZURE_STORAGE.md](AZURE_STORAGE.md) | Azure Storage (premium) |
| [BACKUP_FORMAT.md](BACKUP_FORMAT.md) | The backup file format |

The `atglance` CLI (3.1.0, Linux, Windows and macOS) has its own guides in
[AtGlance-system/Atglance-CLI](https://github.com/AtGlance-system/Atglance-CLI#readme).
