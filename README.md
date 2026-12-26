# AtGlance Management Console: deploy and upgrade

This repository holds only what you need to **install** the AtGlance Management Console (Community
Edition) on a server, or to **upgrade** an existing one: the Docker Compose files, the installer and
updater scripts, and the guides. The console ships as container images; no source code is needed.

**Current release: 3.0.0** (2026-12-01). What is new: [CHANGELOG.md](CHANGELOG.md#300-2026-12-01).

> **Security update:** the 3.0.0 images were rebuilt with PHP 8.2.36, Laravel 12.74 / Symfony 7.4 fixes, Go 1.26.11
> and Debian security updates (same tag `3.0.0`, also `latest`). If you already run 3.0.0, run the
> [updater](#upgrade-also-from-2x) again to get them. Details: [Security updates](CHANGELOG.md#security-updates).

## What 3.0.0 is

The console is a self-hosted web application for your servers: registered systems, service health,
versioned configuration backups and safe restore, workspaces, users, API keys and service accounts,
notifications, scheduled backups (local, S3, Google Drive, and with a licence NFS and Azure), SSO and a
read-only MCP server for AI tools. The `atglance` CLI on each server reports to it.

New in 3.0.0:

- **Agent Monitoring** (premium): servers running the `atglance` CLI 3.x agent show live on **Servers**:
  health, CPU, memory, disk, services, app checks, alerts and notifications, over one outbound WebSocket.
- **Remote Tunnel** (premium): audited browser terminal, file transfer and port forwarding to servers on
  private networks: Direct, bastion and proxy hops, Agent Tunnel connectors, and a reverse tunnel for hosts
  that cannot reach the console.
- **Google Drive backups** (free), an **optional licence step** (without a licence the console is read-only),
  and **HTTPS through a proxy in front of port 8000** (nginx, aaPanel, a load balancer).

It pairs with the **`atglance` CLI 3.1.0** for Linux, Windows and macOS:
[AtGlance-system/Atglance-CLI](https://github.com/AtGlance-system/Atglance-CLI) ([3.1.0 packages](https://github.com/AtGlance-system/Atglance-CLI/tree/main/packages/3.1.0)).

## Images

The same images, with the same digests, are on two registries. Tags: `3.0.0` and `latest`.

| Image | Docker Hub (default) | GitHub Container Registry |
|---|---|---|
| App, worker, scheduler, controller, Agent Monitoring and Remote Tunnel web services | `atglance/ce-atglance-app` | `ghcr.io/atglance-system/atglance/ce-atglance-app` |
| API gateway (Kong, port 8002) | `atglance/ce-atglance-gateway` | `ghcr.io/atglance-system/atglance/ce-atglance-gateway` |
| MCP server | `atglance/ce-atglance-mcp` | `ghcr.io/atglance-system/atglance/ce-atglance-mcp` |
| Agent gateway (Agent Monitoring) | `atglance/ce-atglance-agent-gateway` | `ghcr.io/atglance-system/atglance/ce-atglance-agent-gateway` |
| Tunnel service (Remote Tunnel) | `atglance/ce-atglance-tunnel` | `ghcr.io/atglance-system/atglance/ce-atglance-tunnel` |

`ATGLANCE_REGISTRY` chooses the registry: `atglance` (Docker Hub, the default) or
`ghcr.io/atglance-system/atglance`. Images are published for `linux/amd64`. See
[Choose the registry](INSTALLATION-UPDATE.md#choose-the-registry).

## Requirements

| | |
|---|---|
| Server | Linux (amd64) with Docker Engine and Compose 2.23+ (the installer installs them), or Windows 10/11 / Windows Server with Docker Desktop (Linux containers) |
| Size | 2 vCPU, 2 GB RAM, 5 GB free disk. Agent Monitoring adds four containers (including TimescaleDB) and Remote Tunnel two: plan more memory, and disk for the time series |
| Access | root or sudo (Linux), Administrator (Windows); outbound internet to Docker Hub (or ghcr.io) and GitHub |
| Ports | **8000** web console, **8002** API gateway for the `atglance` CLI. Optional: 80/443 (own domain), 8443 (Agent Tunnel connectors). Keep 3306 and 6379 closed |

## Install

**Linux** (Docker host; the installer installs Docker if it is missing), as root:

```bash
curl -fsSL https://raw.githubusercontent.com/AtGlance-system/atGlance/main/scripts/atglance-installer.sh | sudo bash
```

**Windows** (Docker Desktop in Linux containers mode), PowerShell as Administrator:

```powershell
irm https://raw.githubusercontent.com/AtGlance-system/atGlance/main/scripts/atglance-installer.ps1 | iex
```

The installer checks the host (CPU, memory, Docker, Docker Compose), then runs the updater:
- **new server:** it creates `/opt/atglance` (Windows: `C:\ProgramData\AtGlance`) with a `.env` holding
  long random passwords, pulls the images and starts the console;
- **existing console:** it upgrades it (see below).

To install from the GitHub Container Registry instead of Docker Hub, add
`--registry ghcr.io/atglance-system/atglance` (`| sudo bash -s -- --registry ...`), or on Windows set
`$env:ATGLANCE_REGISTRY = 'ghcr.io/atglance-system/atglance'` first.

Then open `http://<server>:8000` and run the setup wizard (first administrator and organization). The
licence step is optional: without a licence the console is **read-only** (no users, no server
registrations, no API keys, no service accounts) until you add one under **Admin Settings › Licence**.
Get a licence on atglance.live. See [docs/LICENSING.md](docs/LICENSING.md).

Step by step, including manual installs and container services (ECS, Kubernetes):
[INSTALLATION-UPDATE.md](INSTALLATION-UPDATE.md).

## Upgrade (also from 2.x)

On a running console:

```bash
curl -fsSL https://raw.githubusercontent.com/AtGlance-system/atGlance/main/scripts/atglance_update.sh | sudo bash
```

```powershell
irm https://raw.githubusercontent.com/AtGlance-system/atGlance/main/scripts/atglance_update.ps1 -OutFile atglance_update.ps1
powershell -ExecutionPolicy Bypass -File .\atglance_update.ps1
```

The updater backs up the database, refreshes the compose files (keeping the overlays the console was
started with), pulls the newest images, recreates the containers and checks the database and their health.
Data, passwords, settings and the licence are kept. If a check fails it exits with code 2; the backup folder
has a `ROLLBACK.txt` with the exact commands to go back.

**From 2.x to 3.0.0:**
- The console keeps its registry (the updater reads it from `.env` or the running containers): consoles
  installed from this repository's 2.4.0 files stay on the GitHub Container Registry, older ones on Docker
  Hub. Both carry 3.0.0.
- Consoles 2.2 and older need the licence again after the update.
- Agent Monitoring and Remote Tunnel are opt-in: nothing new starts until you add their overlays.
- A proxy in front of port 8000 must send `proxy_set_header X-Forwarded-Proto $scheme;`.

Details: [Upgrade from 2.x to 3.0.0](INSTALLATION-UPDATE.md#upgrade-from-2x-to-300),
[Rollback](INSTALLATION-UPDATE.md#rollback).

## Optional features (overlays and plugins)

Run the commands in the install folder (`/opt/atglance`). Name **every** overlay you use in each
`docker compose up`; the updater keeps them afterwards.

| Feature | Licence | How to turn it on | Guide |
|---|---|---|---|
| Own domain with HTTPS on 80/443 (built-in Caddy) | free | `sudo docker compose -f docker-compose.yml -f docker-compose.domain.yml up -d` | [docs/custom-domain.md](docs/custom-domain.md) |
| NFS Storage | premium | `NFS_<n>_SERVER` / `NFS_<n>_EXPORT` in `.env`, then `sudo docker compose -f docker-compose.yml -f docker-compose.nfs.yml up -d -y` | [docs/NFS_STORAGE.md](docs/NFS_STORAGE.md) |
| Agent Monitoring | premium | `ATGLANCE_AGENT_GATEWAY_SECRET` and `TSDB_PASSWORD` in `.env`, then `sudo docker compose -f docker-compose.yml -f docker-compose.agents.yml up -d` | [docs/AGENT_MONITORING.md](docs/AGENT_MONITORING.md) |
| Remote Tunnel | premium | `sudo docker compose -f docker-compose.yml -f docker-compose.tunnel.yml up -d` | [docs/REMOTE_TUNNEL.md](docs/REMOTE_TUNNEL.md) |
| Remote Tunnel with Agent Tunnel connectors | premium | `sudo docker compose -f docker-compose.yml -f docker-compose.tunnel.yml -f docker-compose.tunnel-connectors.yml up -d` | [docs/AGENT_TUNNEL.md](docs/AGENT_TUNNEL.md) |
| Security Scanner AI analysis (console 4.0.0+) | premium | `ATGLANCE_SECURITY_AI_SECRET` in `.env`, then `sudo docker compose -f docker-compose.yml -f docker-compose.security-ai.yml up -d` | [docs/security-scanner.md](docs/security-scanner.md) |
| Azure Storage | premium | Site Settings › Plugins (no overlay) | [docs/AZURE_STORAGE.md](docs/AZURE_STORAGE.md) |
| Google Drive backups | free | Site Settings › Plugins (no overlay) | [docs/GOOGLE_DRIVE.md](docs/GOOGLE_DRIVE.md) |
| MCP server for AI tools | free | Site Settings › Plugins › MCP Server (no overlay) | [docs/mcp.md](docs/mcp.md) |
| SSO login | free | Site Settings › Plugins (no overlay) | [docs/sso.md](docs/sso.md) |

Create the two Agent Monitoring secrets once:

```bash
cd /opt/atglance
echo "ATGLANCE_AGENT_GATEWAY_SECRET=$(openssl rand -hex 32)" | sudo tee -a .env
echo "TSDB_PASSWORD=$(openssl rand -hex 24)" | sudo tee -a .env
```

Several overlays together, for example:

```bash
sudo docker compose -f docker-compose.yml -f docker-compose.domain.yml -f docker-compose.agents.yml -f docker-compose.tunnel.yml up -d
```

Premium features also need a licence that includes them, then their switch in Site Settings › Plugins.
More: [Optional features](INSTALLATION-UPDATE.md#optional-features-overlays).

## Connect servers

1. In the console, create a personal API key (**Settings › API keys**, starts with `atgla-`).
2. On the server, install the `atglance` CLI 3.1.0 ([packages](https://github.com/AtGlance-system/Atglance-CLI/tree/main/packages/3.1.0)).
3. Log in, register, and (with Agent Monitoring) install the agent:

   ```bash
   sudo atglance login --server http://<console-host>:8002
   sudo atglance system register
   sudo atglance agent install && sudo atglance agent start
   ```

On Windows run the same commands without `sudo` in an elevated PowerShell. CLI guides:
[Atglance-CLI](https://github.com/AtGlance-system/Atglance-CLI#readme).

## Manual install with Docker Compose

```bash
sudo git clone https://github.com/AtGlance-system/atGlance.git /opt/atglance
cd /opt/atglance
sudo cp .env.example .env
# set DB_PASSWORD, DB_ROOT_PASSWORD and REDIS_PASSWORD to long random values, for example:
sudo sed -i "s/^DB_PASSWORD=.*/DB_PASSWORD=$(openssl rand -hex 24)/; s/^DB_ROOT_PASSWORD=.*/DB_ROOT_PASSWORD=$(openssl rand -hex 24)/; s/^REDIS_PASSWORD=.*/REDIS_PASSWORD=$(openssl rand -hex 24)/" .env
sudo docker compose up -d
```

To upgrade a manual install later, run the updater above with `--dir /opt/atglance`, or
`git pull && sudo docker compose pull && sudo docker compose up -d` (with your `-f` overlays).

## Files

| File | Purpose |
|---|---|
| `docker-compose.yml` | The console: app, worker, scheduler, MySQL, Redis, Kong API gateway (`:8002`), MCP server, controller |
| `docker-compose.domain.yml` | Optional: your own domain with HTTPS on ports 80/443 (built-in Caddy) |
| `docker-compose.nfs.yml` | Optional, premium: NFS exports mounted in the console |
| `docker-compose.agents.yml` | Optional, premium: Agent Monitoring (monitoring service, agent gateway, agent worker, TimescaleDB) |
| `docker-compose.tunnel.yml` | Optional, premium: Remote Tunnel (Remote Tunnel service, tunnel service) |
| `docker-compose.tunnel-connectors.yml` | Optional, premium: publishes the Agent Tunnel connector port (`TUNNEL_PORT`, 8443) |
| `docker-compose.security-ai.yml` | Optional, premium (console 4.0.0+): Security Scanner AI analysis (the security AI service, no published port) |
| `.env.example` | Template for `.env` (the installer writes `.env` for you) |
| `scripts/atglance-installer.sh` / `.ps1` | First install, or upgrade, on Linux / Windows |
| `scripts/atglance_update.sh` / `.ps1` | Upgrade an installed console (backup, image pull, database check, rollback on failure) |
| [`integrations/`](integrations/README.md) | Cloud Connect (console 4.0.0+, premium): onboarding scripts and templates for Azure, AWS and Google Cloud, one folder per version, with SHA-256 values and curl commands |
| [`vulndb/`](vulndb/README.md) | Security Scanner (console 4.0.0+, premium): offline vulnerability bundles, one per system, rebuilt every night on the [`vulndb` release](https://github.com/AtGlance-system/AtGlance/releases/tag/vulndb), and the script that builds them |
| [`kubernetes/`](kubernetes/README.md) | Console 4.0.0+ on Kubernetes: Kustomize manifests and a Helm chart, with autoscaling for the console, the API gateway, MCP and Agent Monitoring |
| [`docs/`](docs/README.md) | Guides: licensing, custom domain, Agent Monitoring, Remote Tunnel, storage and backups, users and keys, notifications, SSO, MCP |

## Guides

| Get started | Features | Operate |
|---|---|---|
| [INSTALLATION-UPDATE.md](INSTALLATION-UPDATE.md) | [Agent Monitoring](docs/AGENT_MONITORING.md) | [Scheduled backups and restore](docs/scheduled-backups.md) |
| [Licensing](docs/LICENSING.md) | [Remote Tunnel](docs/REMOTE_TUNNEL.md) | [Storage targets](docs/STORAGE_TARGETS.md) |
| [Custom domain and HTTPS](docs/custom-domain.md) | [Agent Tunnel](docs/AGENT_TUNNEL.md) | [Notifications](docs/notifications.md) |
| [Service accounts](docs/service-accounts.md) | [Reverse tunnel](docs/REVERSE_TUNNEL.md) | [Workspace settings](docs/workspace-settings.md) |
| [API keys](docs/api-keys.md) | [Google Drive](docs/GOOGLE_DRIVE.md) | [API gateway](docs/api-gateway.md) |
| [All guides](docs/README.md) | [NFS](docs/NFS_STORAGE.md), [Azure](docs/AZURE_STORAGE.md) | [CHANGELOG.md](CHANGELOG.md) |

The [wiki](https://github.com/AtGlance-system/atGlance/wiki) has step-by-step pages for install, upgrade,
rollback and troubleshooting.

## Back up

- **`APP_KEY`** in `/app/storage/.env` inside the `app-storage` volume: it encrypts stored secrets. Keep a copy:
  `docker exec ce-atglance-app grep APP_KEY /app/storage/.env`.
- **The database:** the updater makes one before each update; schedule more in Site Settings › Backup & Restore.
