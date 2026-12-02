# Installing and updating AtGlance Community Edition

AtGlance CE runs as Docker containers. This guide covers the first install and every later update.

| I want to | Linux | Windows | Container service |
|---|---|---|---|
| Install | [Part A, Step 1](#step-1-run-the-installer) | [Deploy on Windows](#deploy-on-windows-powershell) | [Part B](#part-b-deploy-on-a-container-service) |
| Update to the newest release | [Updating](#updating) | [Update on Windows](#update-on-windows) | [Upgrade on ECS](#upgrade-on-ecs) |
| Update a manual (git clone) install | [Manual install](#manual-install-clone-the-repository-and-run-docker-compose) | [Manual install on Windows](#manual-install-on-windows-clone-the-repository-and-run-docker-compose) | |
| Upgrade a 2.x console to 3.0.0 | [Upgrade from 2.x to 3.0.0](#upgrade-from-2x-to-300) | [Upgrade from 2.x to 3.0.0](#upgrade-from-2x-to-300) | [Upgrade on ECS](#upgrade-on-ecs) |
| Turn on Agent Monitoring, Remote Tunnel, NFS or a custom domain | [Optional features (overlays)](#optional-features-overlays) | [Optional features (overlays)](#optional-features-overlays) | |
| Use Docker Hub or the GitHub Container Registry | [Choose the registry](#choose-the-registry) | [Choose the registry](#choose-the-registry) | [Choose the registry](#choose-the-registry) |
| Go back to the previous release | [Rollback](#rollback) | [Rollback](#rollback) | |
| Remove AtGlance | [Uninstall](#uninstall) | [Uninstall](#uninstall) | |

The installer and update scripts are in the [`scripts/`](scripts/) folder of this repository.

Choose one of two ways to deploy:

- **[Part A: on a VM](#part-a-deploy-on-a-vm)**: a Linux server (EC2, Azure VM, a VPS, bare metal). One command installs everything, including MySQL and Redis. Use this for most installs.
- **[Part B: on a container service](#part-b-deploy-on-a-container-service)**: AWS ECS (Fargate or EC2), Kubernetes, Azure Container Apps and similar platforms. You use managed MySQL and Redis and run the AtGlance images as services.

Both ways use the same images. They are on Docker Hub (`atglance/*`, the default) and on the GitHub Container Registry (`ghcr.io/atglance-system/atglance/*`) with the same digests: see [Choose the registry](#choose-the-registry). After either part, finish with [After the install](#after-the-install).

## What you deploy

| Component | Image | Runs | Notes |
|---|---|---|---|
| App (web console + API) | `atglance/ce-atglance-app` | default command | Health check `GET /up`. On a VM, host port 8000 is the built-in Caddy proxy (container port 8080), which refuses request bodies over 12 MB; the PHP server (container port 8000) is not published and is reached only by the gateway. |
| Worker | `atglance/ce-atglance-app` | `php artisan queue:work redis --tries=5 --backoff=30,60,120,300,600 --timeout=60 --sleep=3 --max-jobs=1000` | No port |
| Scheduler | `atglance/ce-atglance-app` | `php artisan schedule:work` | No port. Run exactly one. |
| Database | `mysql:8.0` | | Or a managed MySQL 8.0 |
| Cache and queue | `redis:7-alpine` | | Or a managed Redis 7 |
| API gateway | `atglance/ce-atglance-gateway` | default command | Kong, port 8002. Forwards to `http://app:8000`. The `atglance` CLI talks to it. |
| MCP server | `atglance/ce-atglance-mcp` | default command | No published port; reached at `<host>:8002/mcp` through the gateway. Off by default (Site Setting > Plugins > MCP Server). |
| Controller | `atglance/ce-atglance-app` (same image) | `php /app/bin/controller.php` | Container `ce-atglance-controller`. Holds the Docker socket; answers only fixed calls: start/stop/status of `ce-atglance-mcp` and of the Agent Monitoring and Remote Tunnel containers (Plugins switch), and, with `docker-compose.nfs.yml`, mounting the NFS exports in use ([docs/NFS_STORAGE.md](docs/NFS_STORAGE.md)). No published port. |
| Agent Monitoring (optional, premium) | `atglance/ce-atglance-app` (same image), `atglance/ce-atglance-agent-gateway`, `timescale/timescaledb:2.17.2-pg16` | role `agent-monitoring`; `php artisan agents:consume` | Only with `docker-compose.agents.yml` and a licence with Agent Monitoring. `ce-atglance-agent-monitoring` serves the Servers pages and the agents API (health check `GET /up`, no published port). `ce-atglance-agent-gateway` takes the agents' WebSocket connections at `/agent/v1/connect`. `ce-atglance-agent-worker` stores what they send, and `ce-atglance-tsdb` holds the time series. If the monitoring service is down, the Servers pages say so and the rest of the console works. See [docs/AGENT_MONITORING.md](docs/AGENT_MONITORING.md). |
| Remote Tunnel (optional, premium) | `atglance/ce-atglance-app` (same image), `atglance/ce-atglance-tunnel` | role `remote-tunnel`; default command | Only with `docker-compose.tunnel.yml` and a licence with Remote Tunnel. `ce-atglance-remote-tunnel` serves the Remote Tunnel pages, the tunnel service's internal API and Remote Tunnel's scheduled jobs (health check `GET /up`, no published port). `ce-atglance-tunnel` is the tunnel service: Direct and bastion/proxy sessions run here without any published port; Agent Tunnel connectors dial `TUNNEL_PORT` (default 8443, mutual TLS), published only with `docker-compose.tunnel-connectors.yml`. The two create and share their own secret (volume `tunnel-secret`); nothing to set in `.env`. See [docs/REMOTE_TUNNEL.md](docs/REMOTE_TUNNEL.md). |

Images are published for `linux/amd64` only. The installers always deploy the `latest` tag (3.0.0 today); release tags such as `3.0.0` also exist for manual deployments. `docker-compose.yml` deploys `ATGLANCE_VERSION` (default `latest`) from `ATGLANCE_REGISTRY` (default `atglance`, Docker Hub).

**Security update (3.0.0):** the `3.0.0` and `latest` images were rebuilt with PHP 8.2.36, Laravel 12.74 / Symfony 7.4 fixes, Go 1.26.11 and Debian security updates; all five images are public on both registries. A console already on 3.0.0 gets them by running the updater again ([Updating](#updating)). See [CHANGELOG.md](CHANGELOG.md#security-updates).

### Compatibility

| Release | PHP in the console image | Notes |
|---|---|---|
| 3.0.0 | 8.2.36 (pinned, build fails on older) | Agent Monitoring, Remote Tunnel, Google Drive backups, licence step optional, HTTPS through a proxy in front of port 8000. See [CHANGELOG.md](CHANGELOG.md). |
| 2.3.0, 2.4.0 | 8.2.35 (pinned, build fails on older) | Fixes PHP2Shell (CVE-2026-109618, CVE-2026-109619). Host port 8000 served by the built-in Caddy proxy with a 12 MB request limit. See [CHANGELOG.md](CHANGELOG.md). |
| 2.2.0 and older | 8.2.x from the floating `php:8.2-cli` image, as of the build date | May be affected by PHP2Shell. Update to 2.3.0. |

The updater prints the running PHP version after each update and warns when it is older than 8.2.35.

> [!IMPORTANT]
> The `atglance` CLI sends its API calls to the Kong gateway on port **8002** of the management host, and logs out through the app on port **8000** of the same host. Both ports must be reachable from your servers on the same host name. Set the CLI's management URL to `http://<host>:8002` (or `https://<host>:8002` behind TLS).

---

## Part A: Deploy on a VM

Linux server: follow Steps 1 to 3 below. Windows machine: jump to [Deploy on Windows (PowerShell)](#deploy-on-windows-powershell).

### Requirements

| | Minimum |
|---|---|
| OS | Linux: Ubuntu 20.04+, Debian 11+, RHEL / Rocky / Alma 8+, Amazon Linux 2023, Fedora |
| CPU | 2 vCPU, amd64 (arm64 images are not published yet) |
| Memory | 2 GB (1 GB works for small installs) |
| Disk | 5 GB free, more for stored configuration files |
| Access | root or sudo, outbound internet to Docker Hub (or ghcr.io) and GitHub |
| Ports | 8000 (web console) open to users and servers; 8002 (gateway: atglance CLI and the `/mcp` MCP server) open to servers and AI clients |

You do not need Docker installed. The installer installs it.

### Step 1: Run the installer

One command downloads the installer and deploys everything:

```bash
curl -fsSL https://raw.githubusercontent.com/AtGlance-system/atGlance/main/scripts/atglance-installer.sh | sudo bash
```

Or download the file first, read it, then run it:

```bash
curl -fsSL https://raw.githubusercontent.com/AtGlance-system/atGlance/main/scripts/atglance-installer.sh -o atglance-installer.sh
sudo bash atglance-installer.sh
```

Or run it from a clone of this repository. The scripts are in the `scripts/` folder. The clone is removed after a successful install (see step 6 below):

```bash
git clone https://github.com/AtGlance-system/atGlance.git
sudo bash atGlance/scripts/atglance-installer.sh
```

The installer:

1. Checks the server: root, Linux, CPU architecture and memory.
2. Installs Docker and the Docker Compose plugin if they are missing, and starts Docker.
3. Runs the updater (`atglance_update.sh`, next to the installer or downloaded), which does the deploy. On a new server it checks free disk and ports, creates `/opt/atglance` with `docker-compose.yml` and `.env` (random database passwords), pulls the images, starts the containers and waits until every container is healthy. On a server that already runs AtGlance it does a full update with a backup (see [Updating](#updating)).
4. Prints the URL of the setup wizard.
5. If you ran it from a `git clone` of this repository, removes the clone. Everything AtGlance needs is in the install directory and the Docker volumes. The clone is kept when it has uncommitted, untracked or unpushed work, when the install directory is inside it, or with `--keep-clone` (`ATGLANCE_KEEP_CLONE=1`). The updater (`atglance_update.sh`) does the same after a successful update.

To change the defaults, pass options after `bash -s --`:

```bash
curl -fsSL https://raw.githubusercontent.com/AtGlance-system/atGlance/main/scripts/atglance-installer.sh \
  | sudo bash -s -- --dir /opt/atglance
```

| Option | Default | What it does |
|---|---|---|
| `--port` | `8000` | Port for the web console. Keep 8000: the CLI expects it. |
| `--dir` | `/opt/atglance` | Install directory |
| `--registry` | `atglance` | Image registry or namespace: `atglance` = Docker Hub, `ghcr.io/atglance-system/atglance` = GitHub Container Registry |
| `--keep-clone` | off | Keep the git clone the installer ran from |

The installer always deploys the newest release (`latest` images). It needs Docker Compose 2.23 or newer and upgrades an older Compose plugin itself.

### Step 2: Check the containers

```bash
cd /opt/atglance
docker compose ps
```

You see these containers, all `Up` and the app `healthy`:

```
ce-atglance-app        ce-atglance-worker     ce-atglance-scheduler
ce-atglance-db         ce-atglance-redis      ce-atglance-gateway
ce-atglance-mcp        ce-atglance-controller
```

### Step 3: Open the firewall and add HTTPS

- Allow inbound TCP 8000 and 8002 in the security group or firewall. The `atglance` CLI on your servers needs both. Port 8000 is the built-in Caddy proxy in the app container, not the PHP server itself; both ports refuse request bodies over 12 MB.
- MySQL (port 23306) and Redis (port 26379) are reachable only inside the Docker network and are never published. Both need a password: `DB_PASSWORD`, `DB_ROOT_PASSWORD` and `REDIS_PASSWORD` in `.env` have no defaults, and MySQL does not start without them.
- For a custom domain and HTTPS, use the built-in proxy after install: see [Custom domain and HTTPS](docs/custom-domain.md). The install folder also gets `docker-compose.domain.yml`, an opt-in override that the install itself does not use. Any other reverse proxy (nginx, Traefik, a cloud load balancer) in front of port 8000 works too.

Continue with [After the install](#after-the-install).

### Manual install: clone the repository and run Docker Compose

Use this when you cannot run the installer. You need Docker Engine with the Compose plugin and `git`.

```bash
# 1. Clone the repository
sudo git clone https://github.com/AtGlance-system/atGlance.git /opt/atglance
cd /opt/atglance

# 2. Create the settings file and set three long random passwords
sudo cp .env.example .env
sudo nano .env        # set DB_PASSWORD, DB_ROOT_PASSWORD and REDIS_PASSWORD

# 3. Pull the images and start everything
sudo docker compose pull
sudo docker compose up -d

# 4. Check: eight containers Up, app healthy
sudo docker compose ps
```

Then open `http://<server-ip>:8000` for the setup wizard.

Here the clone is the install directory, so the scripts never remove it. To upgrade a manual install:

```bash
cd /opt/atglance
sudo git pull
sudo docker compose pull
sudo docker compose up -d --remove-orphans
```

### Updating

`scripts/atglance_update.sh` updates an existing Linux install to the newest release (`latest`) with checks before and after. Your data, passwords and settings are kept. When the server has no AtGlance install yet, it deploys a new console instead.

The updater does not need a `.env` file. It reads each compose variable from, in order: the environment, the install's `.env` (when there is one), and the containers of the install (environment values, published ports, image names and bind mounts). Then it writes `.env` next to `docker-compose.yml`, so plain `docker compose` commands keep working. Without `--dir`, it uses the folder the containers were deployed from, else `/opt/atglance`.

1. Run the updater as root. Pick one way:

   ```bash
   # One command, no questions
   curl -fsSL https://raw.githubusercontent.com/AtGlance-system/atGlance/main/scripts/atglance_update.sh | sudo bash -s -- --yes

   # Or download, read, then run (asks for confirmation)
   curl -fsSL https://raw.githubusercontent.com/AtGlance-system/atGlance/main/scripts/atglance_update.sh -o atglance_update.sh
   sudo bash atglance_update.sh

   # Or from a clone of this repository (the clone is removed after a successful update)
   git clone https://github.com/AtGlance-system/atGlance.git
   sudo bash atGlance/scripts/atglance_update.sh
   ```

   Add `--dir DIR` if AtGlance is not in `/opt/atglance`.
2. Wait for the summary. "AtGlance is updated and healthy" (exit code `0`) means you are done.
3. If it says a check failed (exit code `2`), read the lines marked `✗`, then follow `ROLLBACK.txt` in the backup folder it prints.

What the updater does:

| Step | What it does |
|---|---|
| 1. Database backup | `mysqldump` (consistent, no lock) to `<dir>/backups/update-<time>/atglance.sql.gz`, checked for corruption and completeness, plus exact row counts of every table, the app's `.env` (APP_KEY) and the compose files. The last 5 backups are kept (`--keep N`). |
| 2. Current checksums | Image ID and registry digest of every running container. The AtGlance images (those tagged with `ATGLANCE_VERSION`) are tagged `:rollback-<time>`. |
| 3. New checksums | Pulls every image of the newest `docker-compose.yml` and compares, and compares each container's compose settings (`docker compose config --hash`). If nothing changed and every container runs: "already up to date" and exit (redeploy anyway with `--force`). |
| 4. Update | Refreshes `docker-compose.yml` and every overlay file in the install folder, keeps the compose overlays the install was deployed with (custom domain, NFS, Agent Monitoring, Remote Tunnel), recreates all containers. An install that uses `docker-compose.tunnel.yml` also gets `docker-compose.tunnel-connectors.yml`, so a connector port it published stays published. Migrations run when the app starts. |
| Default passwords | A secret that still holds the default of the old `docker-compose.yml` (an install started without `.env`) is replaced after the health checks: database accounts with `ALTER USER`, then `.env` and the containers. |
| 5. Health checks | Every service of `docker-compose.yml`: healthy (when it has a health check) or running, and on the new image; every published port answering; no pending migrations; no restart loop; new errors in the app log; disk space. Services labelled optional (MCP, Remote Tunnel) may be stopped. |
| 6. Database check | Live database against the backup: no rows lost (cache, queue, session and log tables may change on their own; a table dropped by a migration is a warning). The backup is restored into a scratch database (`atglance_update_verify`, dropped afterwards) to prove it is complete (`--skip-db-verify` skips this). |

Exit code `0` = updated, installed or already up to date, `1` = stopped before changing anything, `2` = updated or installed but a check failed.
Each backup folder has a `ROLLBACK.txt` with the exact commands: start the previous images again
(`ATGLANCE_VERSION=rollback-<time>`), and only if data is wrong, restore the database dump.

Options: `--dir DIR` (default `/opt/atglance`), `--force`, `--yes` (no confirmation prompt), `--skip-db-verify`, `--keep N`, `--keep-clone`.

On Windows, use `atglance_update.ps1`: see [Update on Windows](#update-on-windows).

#### Upgrade from 2.x to 3.0.0

The updater moves a 2.x console to 3.0.0 like any other update: database backup, new images, migrations,
health and database checks. Data, passwords, settings and the licence (2.3 and later) are kept.

1. **Check the registry the console pulls from.** The updater takes `ATGLANCE_REGISTRY` from, in order, the
   environment, the install's `.env`, and the image names of the running containers; then it writes it to
   `.env`. So a console keeps its registry:
   - installed from Docker Hub (`atglance/*`, consoles up to 2.3): stays on Docker Hub;
   - installed from this repository's 2.4.0 files (`ghcr.io/atglance-system/atglance/*`): stays on the GitHub
     Container Registry, which also has 3.0.0 as `latest`.

   Both work. To switch, set `ATGLANCE_REGISTRY` before you run the updater ([Choose the registry](#choose-the-registry)).
2. **Run the updater** ([Updating](#updating), or [Update on Windows](#update-on-windows)):

   ```bash
   curl -fsSL https://raw.githubusercontent.com/AtGlance-system/atGlance/main/scripts/atglance_update.sh | sudo bash -s -- --yes
   ```

   The summary must end with "AtGlance is updated and healthy". The updater prints the images it deployed.
3. **Licence.** Consoles 2.3 and 2.4 keep their licence. A console updated from 2.2 or older is read-only
   until an admin enters the licence key again or uploads a licence file ([docs/LICENSING.md](docs/LICENSING.md)).
4. **Nothing new starts by itself.** Agent Monitoring and Remote Tunnel are opt-in overlays: turn them on
   afterwards with [Optional features (overlays)](#optional-features-overlays). Then install the `atglance`
   CLI 3.1.0 and its agent on the servers you want to monitor.
5. **A proxy in front of port 8000** (nginx, aaPanel, Apache, a load balancer) must send
   `proxy_set_header X-Forwarded-Proto $scheme;` and `Host` ([docs/custom-domain.md](docs/custom-domain.md)).
   If you added a `docker-compose.override.yml` with a Caddyfile as a workaround for the HTTPS problem on
   older consoles, remove it after the update: `sudo rm docker-compose.override.yml && sudo docker compose up -d app`.

What changes for users: **Servers** is in the top bar (with Agent Monitoring); the Add server dialog of
3.0 previews is not part of 3.0.0, so servers are added on the server with the CLI
(`sudo atglance login`, `sudo atglance system register`).

#### Release contract

The install and update scripts (`atglance-installer.sh`, `atglance-installer.ps1`, `atglance_update.sh`, `atglance_update.ps1`) name no service, image, port or setting of a release. They read everything from `docker-compose.yml`, so a release changes only that file and the images. Keep these rules in `docker-compose.yml` and the scripts need no change:

| Rule | Why |
|---|---|
| Write a setting as `${NAME:-default}`. Write a secret as `${NAME}` (no default), or give it a name ending in `PASSWORD`, `SECRET`, `TOKEN` or `_KEY`. | A secret gets a random value on a new install, and when a release adds it. Every other setting falls back to its default. |
| Tag the AtGlance images with `${ATGLANCE_VERSION:-<release>}` (for example `${ATGLANCE_VERSION:-latest}`). | The updater sets `ATGLANCE_VERSION=latest` and re-tags exactly these images for rollback. The default pins plain `docker compose up` to the release. |
| Give each long-running service a health check (in the image or in the compose file). | The updater waits until the service is healthy; without one it only checks the service is running. |
| Label a service the console starts and stops with `com.atglance.optional: "true"`. | It may be stopped after an update (the MCP server). |
| Keep the database on a `mysql` or `mariadb` image with `MYSQL_DATABASE` and `MYSQL_ROOT_PASSWORD`. | The backup, the restore check and the rollback use them. |
| Keep `ATGLANCE_ROLE: app` on the web app service and the app settings in `/app/storage/.env`. | The backup of `APP_KEY`, the migration check and the log check use that container. |
| Keep the compose project name (`name: atglance`). | The scripts find the install, its containers and its volumes by it. |

A new service, a new setting or a new secret in `docker-compose.yml` is deployed, checked and kept by the existing scripts.

### Upgrade, manage, uninstall

| Task | Command |
|---|---|
| Upgrade (recommended) | `curl -fsSL https://raw.githubusercontent.com/AtGlance-system/atGlance/main/scripts/atglance_update.sh \| sudo bash -s -- --yes` (see [Updating](#updating)) |
| Upgrade (quick) | Run the installer again. It keeps `.env`, passwords and data. Database migrations run when the app starts. It takes no backup and runs no checks. |
| Upgrade a manual (clone) install | `cd /opt/atglance && sudo git pull && sudo docker compose pull && sudo docker compose up -d --remove-orphans` |
| Status | `cd /opt/atglance && docker compose ps` |
| Logs | `docker compose logs -f app` (or `worker`, `scheduler`) |
| Restart | `docker compose restart` |
| Stop | `docker compose down` (data is kept in volumes) |
| Uninstall and delete all data | See [Uninstall](#uninstall). `docker compose down -v` **deletes the database and all stored files.** |

Data lives in three Docker volumes: `atglance_db-data` (MySQL), `atglance_app-storage` (app `.env`, `APP_KEY` and stored files) and `atglance_redis-data`. The overlays add `atglance_tsdb-data` (Agent Monitoring time series), `atglance_tunnel-secret` (Remote Tunnel) and `atglance_nfs-<n>` (NFS mounts, the files stay on the NFS server).

### Optional features (overlays)

The base `docker-compose.yml` runs the console with every free feature. Optional parts come from overlay
files in the same folder, added with `-f`. Always name every overlay you use in the same command: an overlay
left out of a `docker compose up` is removed from the running console. Once a console runs with an overlay,
the updater keeps it.

| Feature | Overlay | Licence | `.env` | Guide |
|---|---|---|---|---|
| Custom domain and HTTPS on 80/443 (built-in Caddy) | `docker-compose.domain.yml` | free | `HTTP_PORT`, `HTTPS_PORT` if 80/443 are taken | [docs/custom-domain.md](docs/custom-domain.md) |
| NFS Storage | `docker-compose.nfs.yml` | premium (`nfs_storage`) | `NFS_<n>_SERVER`, `NFS_<n>_EXPORT` | [docs/NFS_STORAGE.md](docs/NFS_STORAGE.md) |
| Agent Monitoring | `docker-compose.agents.yml` | premium (`agent_monitoring`) | `ATGLANCE_AGENT_GATEWAY_SECRET`, `TSDB_PASSWORD` (required) | [docs/AGENT_MONITORING.md](docs/AGENT_MONITORING.md) |
| Remote Tunnel (Direct, bastion/proxy hops, reverse tunnel) | `docker-compose.tunnel.yml` | premium (`remote_tunnel`) | none | [docs/REMOTE_TUNNEL.md](docs/REMOTE_TUNNEL.md) |
| Remote Tunnel: Agent Tunnel connectors | `docker-compose.tunnel.yml` + `docker-compose.tunnel-connectors.yml` | premium (`remote_tunnel`) | `TUNNEL_PORT` (8443), `TUNNEL_PUBLIC_NAMES`, `ATGLANCE_TUNNEL_PUBLIC_URL` | [docs/AGENT_TUNNEL.md](docs/AGENT_TUNNEL.md) |

Azure Storage, Google Drive, S3, SSO and the MCP server need no overlay: they are switched on in
Site Settings > Plugins.

**Agent Monitoring.** Add the two secrets once, then start the overlay:

```bash
cd /opt/atglance
echo "ATGLANCE_AGENT_GATEWAY_SECRET=$(openssl rand -hex 32)" | sudo tee -a .env
echo "TSDB_PASSWORD=$(openssl rand -hex 24)" | sudo tee -a .env
sudo docker compose -f docker-compose.yml -f docker-compose.agents.yml up -d
```

**Remote Tunnel** (no `.env` values needed):

```bash
sudo docker compose -f docker-compose.yml -f docker-compose.tunnel.yml up -d
# with Agent Tunnel connectors (publishes TUNNEL_PORT, default 8443):
sudo docker compose -f docker-compose.yml -f docker-compose.tunnel.yml -f docker-compose.tunnel-connectors.yml up -d
```

**Several overlays together**, for example a custom domain with Agent Monitoring and Remote Tunnel:

```bash
sudo docker compose -f docker-compose.yml -f docker-compose.domain.yml -f docker-compose.agents.yml \
  -f docker-compose.tunnel.yml up -d
```

Then add a licence that includes the feature (Admin Settings > Licence) and enable its plugin in
Site Settings > Plugins. The plugin switch starts and stops the overlay's containers through the
controller; their data is kept while they are off.

**Turn an overlay off for good:** run `docker compose up -d --remove-orphans` with the overlays you keep.
Its containers are removed; its volumes (`tsdb-data`, `tunnel-secret`, `nfs-<n>`) stay until you delete
them with `docker volume rm atglance_<name>`.

On Windows, run the same `docker compose` commands in `C:\ProgramData\AtGlance` (PowerShell as
administrator), and create the two secrets with any random generator, for example
`-join ((48..57)+(97..102) | Get-Random -Count 64 | % {[char]$_})`.

### Choose the registry

The images are on two registries, with the same digests and tags (`3.0.0` and `latest`):

| Registry | `ATGLANCE_REGISTRY` | Images |
|---|---|---|
| Docker Hub (default) | `atglance` | `atglance/ce-atglance-app`, `-gateway`, `-mcp`, `-agent-gateway`, `-tunnel` |
| GitHub Container Registry | `ghcr.io/atglance-system/atglance` | `ghcr.io/atglance-system/atglance/ce-atglance-app`, `-gateway`, `-mcp`, `-agent-gateway`, `-tunnel` |

- **New install:** Docker Hub unless you pass `--registry ghcr.io/atglance-system/atglance` (Linux) or
  `-Registry ghcr.io/atglance-system/atglance` / `$env:ATGLANCE_REGISTRY` (Windows) to the installer.
- **Existing install:** keeps the registry its containers came from. To switch, set the value in the install's
  `.env`, then run the updater:

  ```bash
  cd /opt/atglance
  sudo sed -i 's#^ATGLANCE_REGISTRY=.*#ATGLANCE_REGISTRY=ghcr.io/atglance-system/atglance#' .env
  grep -q '^ATGLANCE_REGISTRY=' .env || echo 'ATGLANCE_REGISTRY=ghcr.io/atglance-system/atglance' | sudo tee -a .env
  curl -fsSL https://raw.githubusercontent.com/AtGlance-system/atGlance/main/scripts/atglance_update.sh | sudo bash -s -- --yes
  ```

  Use `ATGLANCE_REGISTRY=atglance` the same way to go (back) to Docker Hub. On Windows, edit
  `C:\ProgramData\AtGlance\.env` in an elevated editor, or run the updater with
  `$env:ATGLANCE_REGISTRY = 'ghcr.io/atglance-system/atglance'` set first.
- `docker compose pull` answering `denied` or `unauthorized` for one image means that image is not public
  on that registry: use the other registry.
- `ATGLANCE_VERSION` chooses the tag (`latest` by default). The updater always deploys `latest`; a
  [rollback](#rollback) sets it to `rollback-<time>` until you set `latest` again.

### Rollback

Each update writes `<dir>/backups/update-<time>/` with the database dump, the app's `.env` (`APP_KEY`), the
compose files and a `ROLLBACK.txt` holding the exact commands for that update. Follow it when the updater
ends with exit code `2`, or when the new release misbehaves. On Linux the steps are:

1. **Start the previous images again.** Keep the current `.env`: it holds the passwords the database uses now.

   ```bash
   cd /opt/atglance && cp backups/update-<time>/docker-compose*.yml .
   sudo sed -i 's/^ATGLANCE_VERSION=.*/ATGLANCE_VERSION=rollback-<time>/' .env
   sudo docker compose -f docker-compose.yml [-f <each overlay you use>] up -d --remove-orphans
   ```

2. **Only if data is wrong**, restore the database dump. This replaces **all** current data:

   ```bash
   gunzip -c backups/update-<time>/atglance.sql.gz | docker exec -i ce-atglance-db sh -c 'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -uroot -P23306 atglance'
   ```

3. **Later, return to normal updates:** set `ATGLANCE_VERSION=latest` in `.env`, then run the updater.

Going back from 3.0.0 to 2.x: the 2.x images ignore the Agent Monitoring and Remote Tunnel tables and
containers; the 3.0 overlays' containers are not part of the 2.x compose files and are removed by
`--remove-orphans` (their volumes stay). On Windows, `ROLLBACK.txt` holds the PowerShell commands.

### Uninstall

1. Back up what you may need later: the database (`docker exec ce-atglance-db sh -c 'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysqldump -uroot -P23306 --single-transaction atglance' | gzip > atglance.sql.gz`) and `APP_KEY` ([Back up the app key](#back-up-the-app-key)).
2. Deregister servers you keep using elsewhere (`sudo atglance system deregister`; `sudo atglance agent uninstall` for the agent).
3. In the install folder, stop and remove everything, naming the overlays you use:

   ```bash
   cd /opt/atglance
   sudo docker compose -f docker-compose.yml [-f <each overlay you use>] down -v --remove-orphans
   ```

   `-v` **deletes the database, the stored files and the time series**. Without `-v` the volumes stay.
4. Remove the folder (`sudo rm -rf /opt/atglance`, or `C:\ProgramData\AtGlance` on Windows) and, if you want,
   the images: `docker image ls | grep ce-atglance`.

### Deploy on Windows (PowerShell)

Use `atglance-installer.ps1` on Windows 10/11 or Windows Server. It does the same steps as `atglance-installer.sh`, with Docker Desktop in place of the Linux Docker engine.

#### Requirements

| | Minimum |
|---|---|
| OS | Windows 10/11 (64-bit) or Windows Server 2019+ |
| CPU | 2 vCPU, amd64 (arm64 images are not published yet) |
| Memory | 2 GB free for Docker (1 GB works for small installs) |
| Disk | 5 GB free, more for stored configuration files |
| Software | [Docker Desktop](https://www.docker.com/products/docker-desktop/) running in **Linux containers** mode (the default) |
| Access | An elevated PowerShell (Run as administrator), outbound internet to Docker Hub (or ghcr.io) and GitHub |
| Ports | 8000 (web console) open to users and servers; 8002 (gateway: atglance CLI and the `/mcp` MCP server) open to servers and AI clients |

If Docker is missing, the script tries `winget install Docker.DockerDesktop`, then asks you to start Docker Desktop and run it again.

#### Step 1: Run the installer

Open PowerShell as administrator (Start menu, search PowerShell, right-click, **Run as administrator**). One command downloads the installer and deploys everything:

```powershell
irm https://raw.githubusercontent.com/AtGlance-system/atGlance/main/scripts/atglance-installer.ps1 | iex
```

Or download the file first, then run it:

```powershell
irm https://raw.githubusercontent.com/AtGlance-system/atGlance/main/scripts/atglance-installer.ps1 -OutFile atglance-installer.ps1
powershell -ExecutionPolicy Bypass -File .\atglance-installer.ps1
```

Or run it from a clone of this repository (needs Git for Windows). The clone is removed after a successful install (see step 6 below):

```powershell
git clone https://github.com/AtGlance-system/atGlance.git
powershell -ExecutionPolicy Bypass -File .\atGlance\scripts\atglance-installer.ps1
```

The installer:

1. Checks the machine: administrator rights, CPU architecture and memory.
2. Checks that Docker Desktop is running in Linux containers mode and that Docker Compose is available.
3. Runs the updater (`atglance_update.ps1`, next to the installer or downloaded), which does the deploy. On a new machine it checks free disk and ports, creates `C:\ProgramData\AtGlance` with `docker-compose.yml` and `.env` (random database passwords, limited to Administrators and SYSTEM), pulls every image of `docker-compose.yml`, starts the containers and waits until every container is healthy. On a machine that already runs AtGlance it does a full update with a backup (see [Update on Windows](#update-on-windows)).
4. Prints the URL of the setup wizard.
5. If you ran it from a `git clone` of this repository, removes the clone. Everything AtGlance needs is in the install directory and the Docker volumes. The clone is kept when it has uncommitted, untracked or unpushed work, when the install directory is inside it, or with `-KeepClone` (`ATGLANCE_KEEP_CLONE=1`). The updater (`atglance_update.ps1`) does the same after a successful update.

#### If PowerShell blocks the script

If you see "running scripts is disabled on this system", the execution policy is too strict. Use one of these:

| Option | Command | Scope |
|---|---|---|
| Run once with a bypass (recommended) | `powershell -ExecutionPolicy Bypass -File .\atglance-installer.ps1` | That one run only |
| Allow it in this window | `Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass` then `.\atglance-installer.ps1` | Reverts when the window closes |
| Allow local scripts for your user | `Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned` | Permanent for your user |
| File downloaded in a browser is still blocked | `Unblock-File .\atglance-installer.ps1` | That file |

`Get-ExecutionPolicy -List` shows the current policy for each scope. A Group Policy set by your organization overrides these commands. In that case ask your administrator, or use the bypass option.

#### Options

Pass options to the script, or set the environment variable when you pipe it to `iex` (parameters cannot be passed that way):

```powershell
.\atglance-installer.ps1 -Dir D:\atglance
```

```powershell
$env:ATGLANCE_DIR = "D:\atglance"
irm https://raw.githubusercontent.com/AtGlance-system/atGlance/main/scripts/atglance-installer.ps1 | iex
```

| Option | Environment variable | Default | What it does |
|---|---|---|---|
| `-Port` | `APP_PORT` | `8000` | Port for the web console. Keep 8000: the CLI expects it. |
| `-Dir` | `ATGLANCE_DIR` | `C:\ProgramData\AtGlance` | Install directory |
| `-Registry` | `ATGLANCE_REGISTRY` | `atglance` | Image registry or namespace: `atglance` = Docker Hub, `ghcr.io/atglance-system/atglance` = GitHub Container Registry |
| `-KeepClone` | `ATGLANCE_KEEP_CLONE=1` | off | Keep the git clone the installer ran from |

#### Manual install on Windows: clone the repository and run Docker Compose

Use this when you cannot run the installer. Needs Docker Desktop (Linux containers) and Git for Windows. In PowerShell as administrator:

```powershell
# 1. Clone the repository
git clone https://github.com/AtGlance-system/atGlance.git C:\ProgramData\AtGlance
cd C:\ProgramData\AtGlance

# 2. Create the settings file and set DB_PASSWORD, DB_ROOT_PASSWORD and REDIS_PASSWORD
Copy-Item .env.example .env
notepad .env

# 3. Pull the images and start everything
docker compose pull
docker compose up -d

# 4. Check: eight containers Up, app healthy
docker compose ps
```

Then open `http://localhost:8000` for the setup wizard. Here the clone is the install directory, so the scripts never remove it. To upgrade: `git pull`, `docker compose pull`, then `docker compose up -d --remove-orphans`.

#### Check and firewall

```powershell
cd C:\ProgramData\AtGlance
docker compose ps
```

You see the same eight containers as on Linux. Allow inbound TCP 8000 and 8002 in Windows Firewall. For a custom domain and HTTPS, see [Custom domain and HTTPS](docs/custom-domain.md).

#### Update on Windows

`scripts/atglance_update.ps1` runs the same steps as the [Linux updater](#updating): database backup, image checksums, update of all containers, health checks and a database check against the backup. Your data, passwords and settings are kept.

Like the Linux updater, it does not need a `.env` file (it reads the settings from the containers and writes `.env`), and it deploys a new console when the machine has no AtGlance install yet. See [Release contract](#release-contract).

1. Open PowerShell as administrator.
2. Download and run the updater. Pick one way:

   ```powershell
   # Download, then run (asks for confirmation; add -Yes to skip it)
   irm https://raw.githubusercontent.com/AtGlance-system/atGlance/main/scripts/atglance_update.ps1 -OutFile atglance_update.ps1
   powershell -ExecutionPolicy Bypass -File .\atglance_update.ps1

   # Or from a clone of this repository (the clone is removed after a successful update)
   git clone https://github.com/AtGlance-system/atGlance.git
   powershell -ExecutionPolicy Bypass -File .\atGlance\scripts\atglance_update.ps1
   ```

   Without `-Dir`, the updater uses the folder the running containers were deployed from, else `C:\ProgramData\AtGlance`. Add `-Dir DIR` (or `$env:ATGLANCE_DIR`) to choose another folder.
3. Wait for the summary. "AtGlance is updated and healthy" (exit code `0`) means you are done.
4. If it says a check failed (exit code `2`), follow `ROLLBACK.txt` in the backup folder it prints. It holds the PowerShell rollback commands.

Options: `-Dir DIR`, `-Force` (redeploy even when up to date), `-Yes`, `-SkipDbVerify`, `-Keep N` (backups to keep, default 5), `-KeepClone`.

#### Manage

| Task | Command |
|---|---|
| Upgrade (recommended) | `scripts/atglance_update.ps1` (see [Update on Windows](#update-on-windows)) |
| Upgrade (quick) | Run the installer again. It keeps `.env`, passwords and data, but takes no backup and runs no checks. |
| Logs | `docker compose logs -f app` (or `worker`, `scheduler`) |
| Restart | `docker compose restart` |
| Stop | `docker compose down` (data is kept in volumes) |
| Uninstall and delete all data | `docker compose down -v`. **This deletes the database and all stored files.** |

Continue with [After the install](#after-the-install).

---

## Part B: Deploy on a container service

Use this for AWS ECS, Kubernetes (EKS, AKS, GKE), Azure Container Apps and similar. The steps below use **AWS ECS on Fargate** as the example. [Other platforms](#other-container-platforms) lists what changes.

### How it fits together

```
Users / atglance CLI ──HTTPS──▶ Load balancer ──▶ app service (port 8000)
                                                        │
                        worker service ─────────────────┤
                        scheduler service ──────────────┤
                                                        ▼
                         Managed MySQL 8.0   Managed Redis 7   Shared file system
                         (RDS)               (ElastiCache)     (EFS at /app/storage)
```

### Rules every platform must follow

1. **Shared storage.** Mount one shared, persistent file system at `/app/storage` in the app, worker and scheduler. The app keeps its `.env` and `APP_KEY` there (`/app/storage/.env`), plus uploaded configuration files. On first start the app container creates `.env` and a new `APP_KEY`. The worker and scheduler wait up to 4 minutes for that file.
2. **One scheduler.** Run exactly one scheduler task. Two schedulers run every scheduled backup twice.
3. **One app task during install.** Every app task runs database migrations when it starts. Keep the app at 1 task for the first install and for upgrades. Scale it out after the upgrade finishes. You can also set `ATGLANCE_AUTO_MIGRATE=false` on extra app tasks.
4. **Environment variables.** Set these on the app, worker and scheduler:

   | Variable | Value |
   |---|---|
   | `ATGLANCE_ROLE` | `app`, `worker` or `scheduler` |
   | `DB_CONNECTION` | `mysql` |
   | `DB_HOST` | MySQL host name |
   | `DB_PORT` | `3306` |
   | `DB_DATABASE` | `atglance` |
   | `DB_USERNAME` | `atglance` |
   | `DB_PASSWORD` | from a secret store |
   | `REDIS_HOST` | Redis host name |
   | `REDIS_PORT` | `6379` |
   | `CACHE_STORE` | `redis` |
   | `QUEUE_CONNECTION` | `redis` |

   Do not set `APP_KEY` or `APP_URL` as environment variables. The app keeps them in `/app/storage/.env`, and the setup wizard writes `APP_URL`. An environment variable would override the wizard.

5. **Health check.** HTTP `GET /up` on port 8000 of the app. Allow a start period of at least 60 seconds for the first migration.
6. **Gateway.** Run the gateway. The `atglance` CLI talks to it. The gateway image forwards to `http://app:8000`, so the app must be reachable by the host name `app` from the gateway, for example through ECS Service Connect or a Kubernetes Service named `app`.
7. **Ports on one host name.** Expose the app on port 8000 and the gateway on port 8002 of the same public host name, for example `atglance.example.com:8000` and `atglance.example.com:8002`. The CLI builds both addresses from one management URL.
8. **Request size limit.** Point the load balancer or ingress at container port **8080** of the app (the built-in Caddy proxy, which refuses bodies over 12 MB before PHP parses them), or set a 12 MB request body limit on the load balancer itself. Container port 8000 is the PHP server: keep it for the gateway and the health check only. See [CHANGELOG.md](CHANGELOG.md) (PHP2Shell).

### ECS on Fargate, step by step

#### Step 1: Create the network and the data services

1. Use a VPC with private subnets for the tasks and the databases, and public subnets for the load balancer.
2. Create security groups:
   - `atglance-alb`: inbound 443 and 80 from the internet; inbound 8000 and 8002 from your servers (or the internet).
   - `atglance-tasks`: inbound 8000 and 8002 from `atglance-alb`; inbound 8000 from itself (gateway to app).
   - `atglance-data`: inbound 3306, 6379 and 2049 (NFS) from `atglance-tasks`.
3. Create an **RDS for MySQL 8.0** instance in the private subnets with security group `atglance-data`. Create the database and user:

   ```sql
   CREATE DATABASE atglance CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
   CREATE USER 'atglance'@'%' IDENTIFIED BY '<strong-password>';
   GRANT ALL PRIVILEGES ON atglance.* TO 'atglance'@'%';
   ```

4. Create an **ElastiCache for Redis 7** cluster (cluster mode disabled, no AUTH token) in the private subnets with security group `atglance-data`.
5. Create an **EFS file system** with mount targets in the private subnets and security group `atglance-data`. Create an access point with path `/atglance-storage`, POSIX user `0:0`, and root directory permissions `0:0` and mode `0775`.
6. Store the database password in **Secrets Manager** as `atglance/db-password`.

#### Step 2: Create the ECS cluster and roles

1. Create an ECS cluster, for example `atglance`, with a Service Connect namespace such as `atglance.local`.
2. Create a task execution role with `AmazonECSTaskExecutionRolePolicy` and `secretsmanager:GetSecretValue` on `atglance/db-password`.
3. Create a task role with EFS access (`elasticfilesystem:ClientMount`, `ClientWrite`) on the file system.

#### Step 3: Register the app task definition

Replace the values in `<...>`.

```json
{
  "family": "ce-atglance-app",
  "requiresCompatibilities": ["FARGATE"],
  "networkMode": "awsvpc",
  "cpu": "1024",
  "memory": "2048",
  "runtimePlatform": { "cpuArchitecture": "X86_64", "operatingSystemFamily": "LINUX" },
  "executionRoleArn": "<task-execution-role-arn>",
  "taskRoleArn": "<task-role-arn>",
  "volumes": [
    {
      "name": "app-storage",
      "efsVolumeConfiguration": {
        "fileSystemId": "<efs-id>",
        "transitEncryption": "ENABLED",
        "authorizationConfig": { "accessPointId": "<efs-access-point-id>", "iam": "ENABLED" }
      }
    }
  ],
  "containerDefinitions": [
    {
      "name": "app",
      "image": "atglance/ce-atglance-app:latest",
      "essential": true,
      "portMappings": [{ "name": "app", "containerPort": 8000, "protocol": "tcp" }],
      "mountPoints": [{ "sourceVolume": "app-storage", "containerPath": "/app/storage" }],
      "environment": [
        { "name": "ATGLANCE_ROLE", "value": "app" },
        { "name": "DB_CONNECTION", "value": "mysql" },
        { "name": "DB_HOST", "value": "<rds-endpoint>" },
        { "name": "DB_PORT", "value": "3306" },
        { "name": "DB_DATABASE", "value": "atglance" },
        { "name": "DB_USERNAME", "value": "atglance" },
        { "name": "REDIS_HOST", "value": "<elasticache-primary-endpoint>" },
        { "name": "REDIS_PORT", "value": "6379" },
        { "name": "CACHE_STORE", "value": "redis" },
        { "name": "QUEUE_CONNECTION", "value": "redis" }
      ],
      "secrets": [
        { "name": "DB_PASSWORD", "valueFrom": "<secrets-manager-arn-of-atglance/db-password>" }
      ],
      "healthCheck": {
        "command": ["CMD-SHELL", "curl -fsS http://127.0.0.1:8000/up || exit 1"],
        "interval": 15, "timeout": 5, "retries": 5, "startPeriod": 90
      },
      "logConfiguration": {
        "logDriver": "awslogs",
        "options": {
          "awslogs-group": "/ecs/atglance",
          "awslogs-region": "<region>",
          "awslogs-stream-prefix": "app",
          "awslogs-create-group": "true"
        }
      }
    }
  ]
}
```

Graviton (arm64) tasks need arm64 images, which are not published yet; use x86_64 (`"cpuArchitecture": "X86_64"`).

#### Step 4: Register the worker and scheduler task definitions

Copy the app task definition twice and change only these fields:

| Field | Worker | Scheduler |
|---|---|---|
| `family` | `ce-atglance-worker` | `ce-atglance-scheduler` |
| container `name` | `worker` | `scheduler` |
| `cpu` / `memory` | `512` / `1024` | `256` / `512` |
| `ATGLANCE_ROLE` | `worker` | `scheduler` |
| `command` | `["php","artisan","queue:work","redis","--tries=5","--backoff=30,60,120,300,600","--timeout=60","--sleep=3","--max-jobs=1000"]` | `["php","artisan","schedule:work"]` |
| `portMappings` | remove | remove |
| `healthCheck` | remove | remove |
| `awslogs-stream-prefix` | `worker` | `scheduler` |

Keep the same EFS volume and mount point. All three must share `/app/storage`.

#### Step 5: Create the load balancer

1. Create an Application Load Balancer in the public subnets with security group `atglance-alb`.
2. Create two target groups, both type `IP` and protocol HTTP:
   - `atglance-app`: port 8000, health check path `/up`, success code `200`.
   - `atglance-gateway`: port 8002, health check path `/`, success codes `200-404`.
3. Add HTTPS listeners with an ACM certificate for your domain:

   | Listener | Forwards to | Used by |
   |---|---|---|
   | HTTPS 443 | `atglance-app` | Browsers (web console) |
   | HTTPS 8000 | `atglance-app` | `atglance` CLI logout |
   | HTTPS 8002 | `atglance-gateway` | `atglance` CLI API calls |

   Redirect HTTP 80 to 443.
4. Point your domain (Route 53 or other DNS) at the load balancer.
5. Add `ATGLANCE_TRUSTED_PROXIES=127.0.0.1,::1,<VPC CIDR>` to the app task definition, so the console trusts the load balancer's `X-Forwarded-*` headers. After the install, set the domain in Admin Settings > Plugins > Custom Domain & HTTPS, then on the Site tab with HTTPS "Handled by my platform". See [Custom domain and HTTPS](docs/custom-domain.md).

#### Step 6: Create the services in this order

1. **app**: task definition `ce-atglance-app`, desired count **1**, private subnets, security group `atglance-tasks`, attached to the target group on container port 8000, health check grace period 120 seconds. Turn on Service Connect as a client and server, port name `app`, discovery name `app`, so other tasks reach it at `app:8000`.
2. Wait until the app task is healthy. It has now created `/app/storage/.env` with the `APP_KEY` and run the migrations.
3. **worker**: task definition `ce-atglance-worker`, desired count 1 or more.
4. **scheduler**: task definition `ce-atglance-scheduler`, desired count **exactly 1**. Set maximum percent to 100 and minimum healthy percent to 0 so a deploy never runs two schedulers.
5. **gateway**: see Step 7.

#### Step 7: API gateway

1. Create a task definition `ce-atglance-gateway` with image `atglance/ce-atglance-gateway:latest`, port 8002, 256 CPU / 512 MB. It needs no volume and no environment variables. Health check: `["CMD", "kong", "health"]`.
2. Create a service, desired count 1 or more, with Service Connect as a client, so `app` resolves to the app service. Attach it to the `atglance-gateway` target group on container port 8002.

Your servers set the CLI management URL to `https://<your-domain>:8002`.

Continue with [After the install](#after-the-install). After the install, set your public domain in Admin Settings > Plugins > Custom Domain & HTTPS.

#### Upgrade on ECS

The update scripts are for VM installs only. On a container service:

1. Take an RDS snapshot and back up the EFS file system (it holds `APP_KEY`).
2. Scale the app service to 1 task.
3. Register new revisions of all task definitions with the new image tag.
4. Update the app service. Wait until it is healthy. It runs the new migrations.
5. Update the worker, scheduler and gateway services.
6. Scale the app service back out if needed.

#### Back up on ECS

- **Database**: RDS automated backups and snapshots.
- **Files and `APP_KEY`**: AWS Backup for the EFS file system. The `APP_KEY` in `/app/storage/.env` encrypts stored secrets. If you lose it, the stored S3, SMTP and SSO passwords and API keys cannot be read.

### Other container platforms

The [rules above](#rules-every-platform-must-follow) apply everywhere. This table maps them to each platform.

| Need | Kubernetes (EKS, AKS, GKE) | Azure Container Apps | Google Cloud Run |
|---|---|---|---|
| MySQL 8.0 | RDS, Azure Database for MySQL, Cloud SQL, or a StatefulSet | Azure Database for MySQL Flexible Server | Cloud SQL for MySQL |
| Redis 7 | ElastiCache, Azure Cache for Redis, Memorystore, or a Deployment | Azure Cache for Redis | Memorystore |
| Shared `/app/storage` | `ReadWriteMany` PVC (EFS CSI, Azure Files, Filestore) | Azure Files volume mount | Filestore (NFS) volume mount |
| App | Deployment, 1 replica during install, Service named `app` on 8000, Ingress with TLS | Container app, external ingress on 8000, min replicas 1 | Service on port 8000, min instances 1, CPU always allocated |
| Worker | Deployment with the worker `command` | Container app, no ingress, min replicas 1 | Worker pool or service with CPU always allocated and min instances 1 |
| Scheduler | Deployment, `replicas: 1`, strategy `Recreate` | Container app, no ingress, min and max replicas 1 | Service with CPU always allocated, min and max instances 1 |
| Gateway | Deployment with the gateway image, Service on 8002, exposed on the same host name as the app | Container app, internal ingress on 8002. Put Azure Application Gateway in front so `<host>:8000` reaches the app and `<host>:8002` the gateway | Service on 8002. Put an external HTTPS load balancer in front so `<host>:8000` reaches the app and `<host>:8002` the gateway |
| Secrets | Kubernetes Secret for `DB_PASSWORD` | Container Apps secret | Secret Manager |
| Health check | `readinessProbe` and `livenessProbe` on `GET /up`, port 8000 | Health probe on `/up` | Startup probe on `/up` |

A minimal Kubernetes app Deployment:

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: app
spec:
  replicas: 1
  selector: { matchLabels: { app: ce-atglance-app } }
  template:
    metadata: { labels: { app: ce-atglance-app } }
    spec:
      containers:
        - name: app
          image: atglance/ce-atglance-app:latest
          ports: [{ containerPort: 8000 }]
          env:
            - { name: ATGLANCE_ROLE, value: app }
            - { name: DB_CONNECTION, value: mysql }
            - { name: DB_HOST, value: <mysql-host> }
            - { name: DB_PORT, value: "3306" }
            - { name: DB_DATABASE, value: atglance }
            - { name: DB_USERNAME, value: atglance }
            - name: DB_PASSWORD
              valueFrom: { secretKeyRef: { name: atglance-db, key: password } }
            - { name: REDIS_HOST, value: <redis-host> }
            - { name: REDIS_PORT, value: "6379" }
            - { name: CACHE_STORE, value: redis }
            - { name: QUEUE_CONNECTION, value: redis }
          volumeMounts: [{ name: storage, mountPath: /app/storage }]
          readinessProbe:
            httpGet: { path: /up, port: 8000 }
            initialDelaySeconds: 30
      volumes:
        - name: storage
          persistentVolumeClaim: { claimName: atglance-storage }   # ReadWriteMany
---
apiVersion: v1
kind: Service
metadata:
  name: app
spec:
  selector: { app: ce-atglance-app }
  ports: [{ port: 8000, targetPort: 8000 }]
```

For the worker and scheduler, copy the Deployment, set `ATGLANCE_ROLE`, add the `command`, remove the ports and probe, and use `strategy: { type: Recreate }` for the scheduler. For the gateway, run `atglance/ce-atglance-gateway` with port 8002 and no volume, and expose it with a LoadBalancer Service or Ingress so `<host>:8000` reaches the app and `<host>:8002` reaches the gateway.

---

## After the install

### Run the setup wizard

Open the app URL in a browser: `http://<server-ip>:8000` on a VM, or `https://<your-domain>` behind a load balancer. The wizard asks for:

- the organization name
- your super admin account (email and password)
- the IP address
- the licence (optional): a licence key, or a licence file (`.atgl`) generated on atglance.live > Licences for this console's Installation ID. You can skip it and add it later in **Admin Settings > Licence**. Until a licence is added the console is **read-only**: no users, no server registrations, no API keys and no service accounts can be created. See [docs/LICENSING.md](docs/LICENSING.md).

It ends on a summary page (`/install/info`). Save the details it shows: the page is only available until the first login. After that it redirects to the login page, and the stored super admin password is removed. Log in with the super admin account you created.

A custom domain and HTTPS are set up after the install: see [Custom domain and HTTPS](docs/custom-domain.md).

### Back up the app key

The app creates `APP_KEY` on first start and stores it in `/app/storage/.env`. It encrypts stored secrets, such as S3, SMTP and SSO passwords and API keys. Save a copy somewhere safe:

```bash
docker exec ce-atglance-app grep APP_KEY /app/storage/.env      # VM
```

On a container service, read it from the shared file system or with `aws ecs execute-command` / `kubectl exec`.

### Connect a server

1. In the console, open **Settings** and create an API key. It starts with `atgla-`.
2. On the server, install the `atglance` CLI 3.1.0: packages for Linux, Windows and macOS are in the [Atglance-CLI repository](https://github.com/AtGlance-system/Atglance-CLI/tree/main/packages/3.1.0) (and on the AtGlance downloads page).
3. Log in with the gateway address, `http://<server-ip>:8002` on a VM or `https://<your-domain>:8002` behind a load balancer, and paste the key when asked:

   ```bash
   sudo atglance login --server http://<server-ip>:8002
   ```

4. Register the server, back up its services and check the connection:

   ```bash
   sudo atglance system register
   sudo atglance config backup --all && sudo atglance check
   ```

5. Optional, with Agent Monitoring: `sudo atglance agent install && sudo atglance agent start`. The server shows live on **Servers** ([docs/AGENT_MONITORING.md](docs/AGENT_MONITORING.md)).

Servers that cannot reach the console at all can use a reverse tunnel ([docs/REVERSE_TUNNEL.md](docs/REVERSE_TUNNEL.md)). The gateway on port 8002 is described in [docs/api-gateway.md](docs/api-gateway.md).

## Troubleshooting

| Symptom | Check |
|---|---|
| Installer or updater says Docker Compose is too old | Version 2.23 or newer is needed. The Linux installer upgrades the plugin; on Windows update Docker Desktop. |
| Updater ends with "a check failed" (exit code 2) | Read the lines marked `✗`. The update is applied; `ROLLBACK.txt` in the printed backup folder has the commands to go back. |
| Updater says "No AtGlance install in /opt/atglance" | Pass the install directory: `--dir DIR` (Linux) or `-Dir DIR` (Windows). |
| Installer says a port is in use | Another program uses 8000 or 8002. Stop it. The CLI expects these two ports. |
| CLI says `Connection refused` or times out | Port 8002 (or 8000 for logout) is closed between the server and the management host. Open it in the firewall or security group. |
| CLI gets 404 | The management URL points at the app (8000) or ends in `/api`. Use `http://<host>:8002`. |
| App never becomes healthy | `docker compose logs app`. `migrations failed` means the app cannot reach MySQL: check `DB_HOST`, `DB_PASSWORD` and the security group. |
| App log shows `Access denied for user 'atglance'` and the DB is healthy | The database volume was created with other passwords than the ones in `.env`. See [App fails with "Access denied for user 'atglance'" after an update](#app-fails-with-access-denied-for-user-atglance-after-an-update). |
| Worker or scheduler exits with `/app/storage/.env not found` | The app has not started yet, or the three do not share the same `/app/storage` volume. |
| HTTP 500 on every page after a restore or key change | `APP_KEY` changed. Restore the saved `/app/storage/.env`. |
| Scheduled backups run twice | More than one scheduler is running. Scale it to exactly 1. |
| `docker compose pull` says `denied` or `unauthorized` | The image is not public on that registry. Use the other one: [Choose the registry](#choose-the-registry). |
| `set ATGLANCE_AGENT_GATEWAY_SECRET in .env` or `set TSDB_PASSWORD in .env` | `docker-compose.agents.yml` is used without its two secrets. Add them ([Optional features](#optional-features-overlays)). |
| Servers page says "Monitoring service unavailable" | `ce-atglance-agent-monitoring` is stopped or unhealthy: `docker logs ce-atglance-agent-monitoring`, then `docker compose -f docker-compose.yml -f docker-compose.agents.yml up -d`. Agent Monitoring switched off in Plugins also stops it. |
| Remote Tunnel pages say "Remote Tunnel service unavailable" | `ce-atglance-remote-tunnel` is stopped or unhealthy: `docker logs ce-atglance-remote-tunnel`; `docker exec ce-atglance-controller php artisan tunnel:plugin status`. |
| Every write is refused and admins land on the Licence tab | No active licence: the console is read-only. Add a licence key or file in Admin Settings > Licence ([docs/LICENSING.md](docs/LICENSING.md)). |
| HTTPS domain shows no styles and Log in does nothing (IP:8000 works) | The proxy in front of port 8000 does not send `X-Forwarded-Proto`. Add `proxy_set_header X-Forwarded-Proto $scheme;` ([docs/custom-domain.md](docs/custom-domain.md)). |
| Gateway returns 502 or `name resolution failed` | The gateway cannot resolve `app`. Check Service Connect, or that a Kubernetes Service named `app` exists. |

### App fails with "Access denied for user 'atglance'" after an update

**Symptom.** `docker compose up` or the updater ends with `Container ce-atglance-app Error dependency app failed to start`. The app restarts in a loop and `docker logs ce-atglance-app` shows:

```
SQLSTATE[HY000] [1045] Access denied for user 'atglance'@'172.18.0.5' (using password: YES)
atglance: database not ready, retrying migrations in 5s
```

`ce-atglance-db` still shows `healthy`: its health check (`mysqladmin ping`) succeeds even when the password is wrong.

**Cause.** MySQL stores `DB_PASSWORD` and `DB_ROOT_PASSWORD` in the `atglance_db-data` volume the first time the volume is created, and ignores later changes to them. The containers get the passwords from `.env` each time they are created. If the volume was created with other passwords, the app is locked out. The updater cannot fix this: it takes the passwords from `.env` or from the running containers, and both hold the wrong ones.

**Fix.** Put the passwords the volume was created with into the install's `.env`, then re-create the containers.

1. Find out when the volume was created, and look for the `.env` that was used then, for example a copy in `backups/update-*/` in the install folder.

   ```
   docker volume inspect atglance_db-data --format '{{.CreatedAt}}'
   ```

2. Test a candidate password against the database. Replace `<password>` with the value. `1` in the output means the password is right; `ERROR 1045` means it is not.

   ```
   docker exec -e P='<password>' ce-atglance-db sh -c 'MYSQL_PWD="$P" mysql -uatglance -P23306 -h127.0.0.1 -e "select 1"'
   ```

   Test `DB_ROOT_PASSWORD` the same way with `-uroot`.

3. Back up the install's `.env`, then set `DB_PASSWORD` and `DB_ROOT_PASSWORD` in it to the working values. Change only these two lines. Do not change `REDIS_PASSWORD`: Redis reads it from the environment at every start.

4. Re-create the containers and check the app log. The `Access denied` lines must be gone.

   ```
   docker compose up -d --force-recreate
   docker logs --tail 20 ce-atglance-app
   ```

On Windows the install's `.env` (`C:\ProgramData\AtGlance\.env`) is readable only by Administrators, so edit it and run these steps in an elevated PowerShell.

**Data.** After the fix the app shows the data in the volume as it is now. The data from before the volume was re-created is only in a backup: a `backups/update-*/` folder or a scheduled backup.
