# Changelog

## 4.0.0 (upcoming, not released)

Not released yet: the `latest` and `3.0.0` images do not have these features. Overlay files for it are on this
branch only.

- **Security Scanner** (premium, `security_scanner`): misconfigurations and known vulnerabilities in the cloud
  accounts connected with Cloud Connect and on servers with the atglance agent (CLI 4.0.0+), with compliance
  scores, alerts, an OCSF export for SIEMs, offline vulnerability bundles (published nightly on the `vulndb`
  release, uploads up to 500 MB) and optional AI analysis with `docker-compose.security-ai.yml` (set
  `ATGLANCE_SECURITY_AI_SECRET` in `.env`). Guide: [docs/security-scanner.md](docs/security-scanner.md).
- **Updater**: it also refreshes the cloud, ops-tools, claude-code and security-ai overlays an install already
  uses; an overlay the install does not use is never started.
- **Long jobs on their own workers** (two new containers, `ce-atglance-worker-long` and `ce-atglance-worker-ai`). Cloud and server scans, vulnerability data downloads, workspace backups
  and config migrations (up to 2 hours) run on the `long` queue (`worker-long`), and Ask AI and AI config
  reviews on the `ai` queue (`worker-ai`), both on the `redis-long` connection, whose `retry_after`
  (`REDIS_LONG_QUEUE_RETRY_AFTER`, 7500 s) is longer than any of their timeouts. Before, they ran on the one
  default worker: a 30-minute cloud scan held up e-mails and Ask AI, and with a second worker a job longer
  than the default `retry_after` (90 s) could be started again while it still ran. `docker-compose.yml`, the
  overlays, the Kubernetes manifests and the Helm chart run the two new workers and set
  `QUEUE_LONG_CONNECTION=redis-long`; without that setting every job stays on the default queue.
- **Cloud Connect** (premium): read-only Azure, AWS and Google Cloud inventory and costs, in its own container
  (`docker-compose.cloud.yml`). Onboarding files: `integrations/<provider>/4.1.0/` (4.0.0 kept as published),
  with an opt-in **Security scanning** option that adds one read-only permission set for the security scanner
  (Azure Security Reader, AWS SecurityAudit, Google Cloud `roles/iam.securityReviewer` and `roles/viewer`).
  `CLOUD_CONNECT_FILES_URL` points the wizard and the AWS script at another copy of `integrations/`;
  `php artisan cloud:check-files` checks it.
- **Ops Tools** (super administrator, `docker-compose.ops-tools.yml`): Database Manager, Logs, API Manager and
  the Metrics Database, read-only and for a set time. Guide: [docs/ops-tools.md](docs/ops-tools.md).
- **MCP**: `/mcp` page with a Chat for all users, MCP settings (what is shared with which role and workspace)
  and more MCP tools.
- **Claude Code (headless)** as an AI Connect provider (`docker-compose.claude-code.yml`, image
  `atglance/ce-atglance-claude-code`). Guide: [docs/ai-claude-code.md](docs/ai-claude-code.md).
- **Vulnerability Checks**: Stop check for a running check; one run at a time.
- **Network isolation**: the compose files use four networks. MySQL, Redis and TimescaleDB sit on an
  internal `data` network (no internet) with only the containers that use them; the controller is on
  `control`; the MCP server on an internal `mcp` network with the gateway and the app. Kubernetes:
  NetworkPolicies for db, redis, tsdb and mcp (`networkPolicies.enabled` in the chart). Containers you
  added that use the database must join `atglance_data`.
- **Home page (signed out)**: a banner with an example view, the features, "How it works", and Support and
  Contact cards under the sign-in card. Darker teal text for contrast, a "Skip to main content" link, and a
  show/hide password button on the sign-in form. On the Settings > Site tab the organization logo upload and
  the announcement section are hidden for now.
- Workspaces (was Enterprise Console), Settings (was Site Settings), Cloud Resources in the top bar, circuit
  breakers, agent and cloud notifications, PHP 8.4.
- **Installer** refuses a host with less than 2 GB of RAM (below 1800 MB reported; it only warned before) and
  an arm64 host (the console images are amd64 only, so it failed later with "exec format error"). Nothing is
  installed in either case.
- **Rate limits per CLI host** behind the API gateway (each host has its own counter). Kubernetes: new headless
  service `gateway-pods` and `ATGLANCE_GATEWAY_HOST=gateway-pods` on the `app` pods (manifests and Helm chart).
- **Security**: API gateway on Kong 3.9.5 (was 3.6); agent gateway and tunnel service built with Go 1.26.12.
  The gateway now sends `Server: kong/3.9.5` in its responses.
- **atglance CLI 4.0.0** (pre-release, [Atglance-CLI](https://github.com/AtGlance-system/Atglance-CLI) branch
  `Version4.0.0-cli-packages`): Windows installer `atglance-setup` (`/console-url=URL`), `install.sh` for Linux
  and macOS, and `ATGLANCE_CONSOLE_URL` for the `.deb` and `.rpm`, so a server knows its console from the install.

## 3.0.0 (2026-12-01)

AtGlance Management Console 3.0.0 adds live server monitoring with agents, secure access to servers on
private networks, Google Drive backups and an optional licence step. Images: `atglance/ce-atglance-*` on
Docker Hub (the default) and `ghcr.io/atglance-system/atglance/ce-atglance-*` on the GitHub Container
Registry, tags `3.0.0` and `latest`, same digests. It pairs with the `atglance` CLI **3.1.0**
([packages](https://github.com/AtGlance-system/Atglance-CLI/tree/main/packages/3.1.0) for Linux, Windows and macOS).

### Security updates

The 3.0.0 images were rebuilt with these updates and pushed again under the same tags (`3.0.0` and `latest`) on
both registries. Run the updater (or `docker compose pull` and `up -d`) to get them, also if you already run
3.0.0.

- **PHP 8.2.36** (was 8.2.35): the November 19, 2026 PHP fixes, CVE-2026-129496 and others. The image build
  fails on an older PHP.
- **Laravel 12.74.0 and Symfony 7.4.24/7.4.25:** fixes the `symfony/mailer` `require_tls` bypass and STARTTLS
  reply injection (CVE-2026-133751, CVE-2026-133755), untrusted forwarded headers in inline fragments
  (`symfony/http-kernel`, CVE-2026-133743), `symfony/routing`, and Laravel concurrency task output injection
  (CVE-2026-128083). `composer audit` is clean.
- **Debian security updates** of the base image (`linux-libc-dev` CVE-2026-99362).
- **Go 1.26.11** for the tunnel service and the agent gateway (Go 1.23 is end of life; CVE-2026-97054 in
  `net/http` `MaxBytesReader`, used by the tunnel file upload, and others). `golang.org/x/crypto` 0.59.0 (SSH
  fixes) and `go-redis` 9.24.1 (GO-2025-3540) in the agent gateway. `govulncheck` reports nothing.
- **MCP image:** Python `3.12.16-slim` and pip 26.2.2 or newer (CVE-2026-133949: pip shipped compromised CA
  certificates).
- No CRITICAL findings in a Trivy scan of any of the five images.
- PHP 8.2 security support ends on 31 Dec 2026; a move to PHP 8.4 follows in a later release.

### New: Agent Monitoring (premium)

- Servers that run the `atglance` CLI 3.x agent show live on **Servers** (in the top bar): health (Online,
  Degraded, Delayed, Offline, Paused), CPU, memory, disk, network, services, application checks (HTTP, TCP,
  TLS certificate, process), events and requests. The agent keeps one outbound WebSocket connection; no
  inbound port opens on the server. Linux, Windows Server and macOS.
- **Alerts and notifications:** server offline, service stopped or failed, service heartbeat missed, app check
  failing, with thresholds per server and per service, mute times, repeat notifications, Acknowledge and
  Resolve on the Alerts page.
- **Monitoring controls:** turn monitoring off and on per server (also in bulk) and per service, alerts off for
  noisy services, **Restart monitoring** (collectors) and **Restart agent** from the console, automatic
  recovery of a failed collector, and **Update agent** to the latest CLI release from the server's Request menu.
- **Data:** time series in TimescaleDB, with **Data retention** settings in Settings > Agents (raw metrics,
  5-minute averages, heartbeats, check results, outages and alerts, events, request output) and **Clean up
  now**. **Remove old servers** removes servers offline for more than N days; registered systems and their
  configuration backups are kept.
- Runs in its own containers from the new overlay **`docker-compose.agents.yml`**: `ce-atglance-agent-monitoring`
  (the Servers pages and the agents API), `ce-atglance-agent-gateway`, `ce-atglance-agent-worker` and
  `ce-atglance-tsdb`. If the monitoring service is down, its pages say "Monitoring service unavailable" and the
  rest of the console keeps working. The Plugins switch starts and stops these containers.
- Guide: [docs/AGENT_MONITORING.md](docs/AGENT_MONITORING.md); screens and API: [docs/console-agents.md](docs/console-agents.md).

### New: Remote Tunnel (premium)

- Secure, audited access to servers on private networks: browser terminal, file transfer (SFTP), web page and
  TCP port forwarding. Your organization provides the network; Remote Tunnel uses it.
- **Sites and connection profiles:** **Direct** (routes you already have: VPN, MPLS, peering), **bastion and
  proxy hops** (SSH bastions, SOCKS5, HTTP CONNECT, host-key pinning), **Agent Tunnel** connectors (an
  outbound-only connector in the remote network, mutual TLS, several per Site for high availability) and a
  **published gateway** for connectors behind a DMZ.
- **Reverse tunnel** for hosts that cannot reach the console: the tunnel service keeps an SSH connection to each
  host and forwards `127.0.0.1:8002` there to the console's API gateway, so the CLI and the agent work with no
  inbound port.
- **SSH certificates** from the console SSH CA (5-minute certificates, nothing secret stored), terminal
  recordings, allow-lists, session limits, per-workspace permissions, health, alerts and diagnostics.
- Runs in its own containers from the new overlay **`docker-compose.tunnel.yml`**: `ce-atglance-remote-tunnel`
  and `ce-atglance-tunnel`. They create their shared secret themselves (nothing to set in `.env`). Agent Tunnel
  connectors also need **`docker-compose.tunnel-connectors.yml`**, which publishes `TUNNEL_PORT` (8443). The
  connector itself is downloaded separately (atglance.live › Downloads › Remote Tunnel Connector).
- Not included: Site-to-Site IPsec, Point-to-Site VPN and the subnet router.
- Guides: [docs/REMOTE_TUNNEL.md](docs/REMOTE_TUNNEL.md), [docs/AGENT_TUNNEL.md](docs/AGENT_TUNNEL.md),
  [docs/REVERSE_TUNNEL.md](docs/REVERSE_TUNNEL.md), [docs/HOPS.md](docs/HOPS.md),
  [docs/PUBLISHED_GATEWAY.md](docs/PUBLISHED_GATEWAY.md), [docs/tunnel-setup-azure-aws.md](docs/tunnel-setup-azure-aws.md).

### New: Google Drive backups (free)

- Keep copies of the Database and Configuration & console files backups in your own Google Drive and restore
  from them, with your own Google OAuth client (Web application, or Desktop app for consoles without HTTPS).
  The console asks for the `drive.file` scope only. Schedules, copies to keep, encryption, checksums and
  pre-restore snapshots work as for S3, NFS and Azure. See [docs/GOOGLE_DRIVE.md](docs/GOOGLE_DRIVE.md).

### Licensing

- **The licence step is optional:** the installer and the setup wizard finish without a licence. Until one is
  added in Admin Settings > Licence, the console is read-only: no users, no server registrations, no API keys
  and no service accounts can be created.
- Licence key activation shows the real cause when atglance.live cannot be reached (DNS, refused, timeout,
  TLS), retries temporary errors, and has a **Test connection** button. See [docs/LICENSING.md](docs/LICENSING.md).
- Premium features are NFS Storage, Azure Storage, Remote Tunnel and Agent Monitoring; the Premium Features
  bundle includes all of them.

### Fixed

- **HTTPS through a proxy in front of port 8000.** A host nginx (aaPanel, Plesk) or a load balancer that ends
  TLS and forwards to port 8000 now gets a working HTTPS console. Before, the built-in proxy replaced the
  proxy's `X-Forwarded-Proto: https` with `http`, and browsers blocked the CSS and the login form as mixed
  content (no styles, login did nothing). The built-in proxy now passes on `X-Forwarded-Proto`, `-Host` and
  `-For` from private addresses; other ranges: `ATGLANCE_FRONT_PROXIES`.
- **Deregistered servers stop reporting.** A deregistered (inactive) server's agent no longer sends metrics;
  reactivating the server turns monitoring on again. Monitoring that an admin turned off stays off.
- **Service accounts on servers in no workspace.** A server registered without `--workspace` could not use a
  service account (`403 Service account lacks systems.register`), so its daily schedule could not run. Setting
  the key now moves the server to the account's workspace when that is unambiguous; otherwise the console
  answers `422 SYSTEM_HAS_NO_WORKSPACE` with what to do.

### Other changes

- **Servers** is in the top bar; Servers, Service heartbeat and Requests are no longer in the sidebar.
- Darker muted text and status badges for readability; the Vulnerabilities tile no longer shows zero counts in red.
- The Add server dialog of the 3.0 previews is not part of 3.0.0. Add a server on the server itself:
  `sudo atglance login`, `sudo atglance system register` (and `sudo atglance agent install` for monitoring).
- `docker-compose.yml` and `.env.example` default to Docker Hub (`ATGLANCE_REGISTRY=atglance`) and the tag
  `latest`. Existing installs keep the registry they run from.
- The updaters fetch and keep the new overlays.

### What you must do

1. **Update** with the updater; data, passwords, settings and the licence are kept:

   ```bash
   curl -fsSL https://raw.githubusercontent.com/AtGlance-system/atGlance/main/scripts/atglance_update.sh | sudo bash -s -- --yes
   ```

   ```powershell
   irm https://raw.githubusercontent.com/AtGlance-system/atGlance/main/scripts/atglance_update.ps1 -OutFile atglance_update.ps1
   powershell -ExecutionPolicy Bypass -File .\atglance_update.ps1
   ```

   The console keeps its registry: consoles installed from this repository's 2.4.0 files pull from the GitHub
   Container Registry, older ones from Docker Hub; both have 3.0.0. Details:
   [INSTALLATION-UPDATE.md](INSTALLATION-UPDATE.md#upgrade-from-2x-to-300).

   **Already on 3.0.0?** Run the updater once more: it pulls the rebuilt `latest` images with the security
   updates above (same version number, new digests).
2. **Consoles 2.2 and older** need the licence again after the update (licence key or file in Admin Settings >
   Licence).
3. **Agent Monitoring** (optional): add `ATGLANCE_AGENT_GATEWAY_SECRET` and `TSDB_PASSWORD` to `.env` and start
   `docker-compose.agents.yml`; then install the `atglance` CLI 3.1.0 and its agent on your servers.
   **Remote Tunnel** (optional): start `docker-compose.tunnel.yml` (and `docker-compose.tunnel-connectors.yml` for
   Agent Tunnel). Both need a licence that includes them. See
   [INSTALLATION-UPDATE.md](INSTALLATION-UPDATE.md#optional-features-overlays).
4. **A proxy in front of port 8000** must send `proxy_set_header X-Forwarded-Proto $scheme;` and `Host`
   (aaPanel's reverse proxy template does not). Remove a `docker-compose.override.yml` Caddyfile workaround if
   you added one.
5. Requirements are unchanged for the base console (2 vCPU, 2 GB RAM, ports 8000 and 8002). Agent Monitoring
   and Remote Tunnel add containers (four and two); plan memory and disk for the TimescaleDB time series.

## 2.3.0 (unreleased)

### Security advisory: PHP2Shell (CVE-2026-109618, CVE-2026-109619)

**Severity: critical.** These are two unauthenticated remote code execution flaws in the PHP runtime, also called "Black October":
- A single multipart POST is enough. PHP parses it before the console's own code (Laravel) runs, so login and API keys do not protect against it.
- One flaw needs a memory-limit failure while PHP parses the form.
- The other abuses session upload progress, which PHP turns on by default.

Every AtGlance console image up to and including 2.2.0 ran on the floating `php:8.2-cli` base image. Whether an image is affected depends on the PHP version it was built with. PHP 8.2.35, 8.3.36, 8.4.27 and 8.5.12 fix the flaws.

**What changed in 2.3.0:**
- **Patched runtime:**
  - the console image is pinned to `php:8.2.35-cli`;
  - the build fails on any older PHP and prints `php -v` in the build log;
  - the updater warns when a running console has PHP older than 8.2.35.
- **PHP hardening** (`docker/php/zz-atglance.ini`):
  - session upload progress is turned off;
  - `memory_limit` is 256M;
  - `post_max_size` is 12M and `upload_max_filesize` is 10M;
  - `max_file_uploads` is 5 and `max_input_vars` is 1000;
  - `expose_php` is Off.
- **Request size limit at the edge:**
  - Caddy and the Kong gateway refuse request bodies over 12 MB with `413`, before PHP parses them. Config uploads stay limited to 10 MB.
  - Kong also rate limits the config upload routes to 60 requests per minute per IP: `/files/upload`, `/config-files/upload` and `POST /api/v1/config-files`.
- **The PHP server is no longer exposed:**
  - Host port 8000 is now served by the built-in Caddy proxy in the app container. The URL `http://<host>:8000` is unchanged.
  - The PHP development server (`php artisan serve`) is reached only through Caddy and, inside the Docker network, through the gateway. The CLI keeps using port 8002, and port 8000 for logout.
- **Pinned release:** `docker-compose.yml` and the Helm chart default to `2.3.0` instead of `latest`.

**What you must do:**
1. **Update now.** Run the updater, or re-run the installer, which runs it. At the end the updater must show `PHP 8.2.35 (PHP2Shell fixed)` or newer.
   - On Linux, as root:

     ```bash
     curl -fsSL https://raw.githubusercontent.com/AtGlance-system/atGlance/main/scripts/atglance_update.sh | sudo bash -s -- --yes
     ```

   - On Windows, in an administrator PowerShell:

     ```powershell
     irm https://raw.githubusercontent.com/AtGlance-system/atGlance/main/scripts/atglance_update.ps1 -OutFile atglance_update.ps1
     powershell -ExecutionPolicy Bypass -File .\atglance_update.ps1
     ```

   See [INSTALLATION-UPDATE.md](INSTALLATION-UPDATE.md#updating) for details.
2. **If your console was reachable from the internet before you updated**, assume it may have been compromised. Rotate:
   - every API key (`atgla-...`) and service account key (`atgsa-...`), in the console under Settings and Service Accounts;
   - the database passwords: `DB_PASSWORD` and `DB_ROOT_PASSWORD` in the install directory's `.env`. Change them in MySQL first, then in `.env`, then run `docker compose up -d`;
   - the Redis password (`REDIS_PASSWORD`);
   - the SMTP, S3 and SSO secrets stored in the console.

   Review the activity log and the security events for unknown sign-ins or changes.
3. Consoles on Kubernetes or a container service that send traffic straight to container port 8000 should point their load balancer at container port **8080** (Caddy). They should also set a 12 MB request body limit on their ingress or load balancer.

### Other changes in 2.3.0

- Licence files (`.atgl`): offline activation with a licence key or a licence file. See [docs/LICENSING.md](docs/LICENSING.md).
- System keys are stored only as hashes. A migration clears the plaintext copies that are left.
