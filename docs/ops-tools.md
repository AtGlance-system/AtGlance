# Ops Tools (super administrator)

The Database Manager (phpMyAdmin), a log viewer (Logs), the API Manager (Kong Manager) and the Metrics Database (Adminer) for
troubleshooting: read the console database, the logs of every service, the API gateway's routes, services and plugins, and
Agent Monitoring's metrics. Read-only, off by default, for the super administrator only.

The Metrics Database appears only while the Agent Monitoring plugin is on (licence feature `agent_monitoring` and
**Plugins**, Agent Monitoring turned on). Turning the plugin off also turns this tool off within a minute; it stays
off when the plugin comes back, until you turn it on again.

## Turn them on and off

1. Sign in as the super administrator.
2. Press `Ctrl`+`Alt`+`X` on any console page. The **Ops Tools** page opens (`/admin/ops-tools`).
   It is in no menu.
3. Tick the tools you need (Database Manager, Logs, API Manager and, with Agent Monitoring, Metrics Database; all are ticked), choose how long they
   stay on (1, 2, 4 or 8 hours) and press **Turn on**. Only the ticked tools start.
4. Open a tool from the page, or from the links in the top bar (`/_ops/phpmyadmin/`, `/_ops/logs/`,
   `/_ops/kong/`, `/_ops/tsdb/`). The top bar shows only the tools that are on.
   The Database Manager asks for a user and password: use `atglance_ro` and the password shown on the page.
   The Metrics Database asks only for a password (the user `atglance_ro` is filled in): use the one shown on its own
   card. The two passwords are different.
5. While Ops Tools are on, each tool card has its own **Turn on** / **Turn off** button. A tool that
   is off is stopped and its address answers 403. Turning the Database Manager or the Metrics Database off
   drops its `atglance_ro` user; turning it on again creates the user with a new password. Turning off the last tool turns Ops
   Tools off.
6. When you are done, press `Ctrl`+`Alt`+`X` again and press **Turn all off**, or use the power
   button in the top bar. They also switch off by themselves when the time is up (the timer is for
   Ops Tools as a whole; turning one tool on does not extend it).

## Containers: CPU and memory

The top of the Ops Tools page shows the running `ce-atglance-*` containers: their number and total CPU and
memory in tiles, and a list (press **Show containers**; hidden by default) with each container's status
(healthy or unhealthy when it has a health check), CPU and memory. Below it come the tools (Database Manager, Logs, API Manager), then the database restart.
It is off by default: press **Turn on** on the card to load it (each visit starts off). It works whether
the tools are on or off, and refreshes every 10 seconds while it is on and the tab is visible.

- CPU is a share of one core (100% = one full core); the tile also shows the share of all host cores.
- Memory leaves out the page cache, like `docker stats`; the bar is relative to the host's memory
  (or the container's limit when it has one).
- Values are one sample each, not averages.
- Controller route: `GET /ops/stats` (read-only); console route `GET /admin/ops-tools/stats`
  (super administrator, at most 30 requests a minute).

## Restart the database container

The **Database container** card at the bottom of the Ops Tools page restarts `ce-atglance-db` when MySQL
hangs. Type `restart`, confirm it is you and press **Restart database**. To confirm, use one of:

- your own password;
- your PIN (choose **PIN**; shown when you have set one);
- when SSO is on: **Sign in again with <provider>**. You sign in with the provider again and come back to
  the page; the restart is then allowed once, within 5 minutes, and only if the SSO account has the same
  email as the signed-in super administrator. Nobody is signed in or created by it.

A wrong password or PIN restarts nothing and is written to Recent Activity (`ops_tools.db_restart_denied`). It works whether the tools are on or off.

- Docker stops MySQL cleanly (up to 30 seconds) and starts it again; the page then waits up to 90 seconds
  until the console reaches the database, and resets the database circuit breaker.
- Meanwhile the console is unavailable: pages and the API answer 503 with `Retry-After` (see
  `docs/circuit-breaker.md`), and the CLI retries later.
- Written to Recent Activity (`ops_tools.db_restart`) before the restart. At most 3 restarts in 10 minutes.
- Controller route: `POST /ops/db/restart`.

Turning them on or off is written to Recent Activity (`ops_tools.enabled`, `ops_tools.disabled`,
and `ops_tools.tool_on`, `ops_tools.tool_off` for one tool).

## AtGlance Workspace

The last card of the page shows the built-in **AtGlance Workspace** (`workspaces.is_system`), created by the
4.0.0 migration. A later release will add the console's own containers to it as systems. Until then it is
empty: it cannot be deleted, nothing can be added to it (users, systems, cloud connections), and it is not
listed with the other workspaces anywhere in the console.

## Install

Add `docker-compose.ops-tools.yml` to the compose files of the deployment:

```
docker compose -f docker-compose.yml -f docker-compose.ops-tools.yml up -d
```

Without it, **Turn on** reports that Ops Tools are not installed. The containers publish no port.
While the tools are off, the console stops the containers again every minute (`ops-tools:health`),
also after an install or update started them.

## How it works

| Part | What it does |
|---|---|
| `ce-atglance-ops-phpmyadmin` | phpMyAdmin (`phpmyadmin:5.2.2-apache`) on the console database (`db:23306`). No other server can be chosen. |
| `ce-atglance-ops-kong-manager` | Kong Manager on a separate DB-less Kong node from the gateway image, with the same baked configuration (`kong/kong.yml`): every route, service and plugin of the gateway. The live gateway (`ce-atglance-gateway`) is never changed. Caddy serves its `kconfig.js`, where the browser builds the Admin API address from its own (`window.location.origin + '/_ops/kong-api'`). |
| `ce-atglance-ops-logs` | The log viewer page (console image, `php -S`, files in `composer/ops-logs/`). Lists every `ce-atglance-*` container and the console's `storage/logs/*.log`; last 200 to 5000 lines, search, errors only, auto-refresh, download. It has no Docker access and no database: it asks the controller. |
| Controller (`GET /logs/containers`, `/logs/container`, `/logs/files`, `/logs/file`) | Reads the logs from Docker and `storage/logs`, masks passwords, tokens, keys, `Authorization` headers, `base64:` keys, private keys and passwords in URLs, and answers only while `ce-atglance-ops-logs` runs, and only to that container: the caller's address must be one of its network addresses (other containers get 403). Fixed container name pattern and file names only. |
| `ce-atglance-ops-tsdb` | Adminer 6.3.2 (console image, `php -S`, `composer/ops-tsdb/`: the release's `adminer.php`, SHA-256 `818b2f21c0a7b230e6cf30899a941ad858d2d0209d186350247197f4c0929f28`, and `index.php`, which locks it to PostgreSQL, the server `tsdb`, the database `atglance_metrics` and the user `atglance_ro`, whatever the address or the form says). No "remember me", no version check against adminer.org. |
| Controller (`POST /ops/start`, `/ops/stop`, `GET /ops/status`) | `/ops/start` with `{"services": [...], "db_password": "...", "tsdb_password": "..."}` starts the listed tools and stops the others. With phpMyAdmin and a password it creates `atglance_ro` with that password; with phpMyAdmin and no password it keeps the user as it is; without phpMyAdmin it drops the user. `tsdb_password` does the same for the Metrics Database's `atglance_ro` in `ce-atglance-tsdb` (through `psql` in that container; the password goes through the exec environment and a psql variable). `/ops/stop` stops all of them and drops both users. |
| Caddy (`/_ops/*`) | Asks the console (`GET /ops-tools/authorize`, with the requested path in `X-Forwarded-Uri`) before every request: 204 only when the tool under that path is on. Serves `/_ops/phpmyadmin/`, `/_ops/logs/`, `/_ops/tsdb/` (full path kept), `/_ops/kong/` and `/_ops/kong-api/` (the Admin API, GET, HEAD and OPTIONS only). |
| `ops-tools:health` (every minute) | Switches the tools off when the time is up; stops the container of any tool that is off; turns the Metrics Database off when Agent Monitoring is off (and Ops Tools off when it was the only tool). |

## Security

- The keyboard shortcut only hides the page. Access is checked on the server: the Ops Tools routes
  need the super administrator role, and Caddy lets a `/_ops/` request through only when the
  console answers 204 for the signed-in user and path (super administrator, active, that tool on). Anyone else
  gets 403.
- Read-only database access comes from MySQL, not from phpMyAdmin: `atglance_ro` has only `SELECT`, and
  never sees these tables: `web_sessions`, `sessions`, `session_tokens`, `personal_access_tokens`,
  `password_reset_tokens`, `jobs`, `failed_jobs`, `cache`, `cache_locks`. In every other table it does not see
  the columns `password`, `password_hash`, `pin`, `remember_token`, `token`, `token_encrypted`, `payload`,
  `request_payload`, `secret`, `secrets`, `secret_encrypted` and `key_encrypted` (column-level grants). A table
  with such a column (for example `users`) cannot be opened with **Browse** (`SELECT *` is refused): query it
  with the columns you need, for example `SELECT id, email, rbac_id FROM users`. The user has at most 10
  connections. A new password is made each time the tools are turned on; turning them off drops the user. The
  password is stored encrypted with `APP_KEY` while the tools are on.
- The Metrics Database's `atglance_ro` is a PostgreSQL role in the TimescaleDB container: `CONNECT`, `USAGE` and
  `SELECT` on schema `public` only (metrics, 5-minute rollups, check results, heartbeats), every transaction
  read-only (`default_transaction_read_only`), a query stops after 30 seconds, at most 10 connections. Even a
  `BEGIN READ WRITE` cannot change a table: the role has no `INSERT`, `UPDATE` or `DELETE`. A new password is
  made each time the tool is turned on; turning it off ends its sessions and drops the role.
- Other secrets in the database stay encrypted with `APP_KEY` (cloud credentials, storage keys, licence data).
- Kong Manager open source has no user accounts. It runs on its own Kong node, so even a write
  would not reach the gateway, and Caddy refuses every Admin API method except GET, HEAD and
  OPTIONS.
- Logs: masking is pattern-based (`password=`, `token:`, `Bearer ...`/`Basic ...`, `atgla-`/`atgsa-`/`atgss-`/`atgag-`/`atgct-` keys, `base64:` keys, private
  keys, `user:password@` in URLs). A secret printed in another form can still show: treat the log viewer like
  the server's own logs.
- The tools switch off after at most 8 hours.
- With `ATGLANCE_PROXY=off` (your own proxy in front of the console) the `/_ops/` routes are not
  served. Add them to your proxy with the same `forward_auth` check, or leave the tools off.
