# Agent Monitoring: screens and APIs

The console side of Agent Monitoring (premium feature `agent_monitoring`). Behaviour, thresholds and
retention, and how to set it up: [AGENT_MONITORING.md](AGENT_MONITORING.md).

## Screens

| Page | Route | What |
|---|---|---|
| Servers | `/servers` | Health, CPU, memory, services, collectors per server; tabs All, Online, Offline (with outages), Paused; Monitoring switch per row, bulk on/off, Settings panel (monitoring, alert settings, collectors with Restart, services with Monitor/Alerts switches, app checks); Request menu (details, Restart monitoring, Restart agent, Update agent) |
| Service heartbeat | `/servers/services` | Every reported service across servers, with Monitor and Alerts switches |
| Alerts | `/servers/alerts` | Open and recent alerts, Acknowledge, Resolve |
| Requests | `/servers/requests` | Requests sent to servers and their output |
| Site Settings > Agents | `/admin/settings?tab=agents` | Mode, heartbeat, thresholds, automatic recovery, notifications, retention |

Live data: `GET /agents/live` every 5 s (Servers page and live marks).

## Who may do what

| Permission | Who |
|---|---|
| View (`agents.view`) | Administrator: all servers; admin: servers in their workspaces; user: their own systems or their workspaces' |
| Configure (`agents.configure`) | Administrator, or a workspace admin for servers in workspaces they administer: monitoring switches, alert settings, services, checks, Restart monitoring, Acknowledge/Resolve |
| Revoke (`agents.revoke`) | Same as configure |

A server the user may not view answers 404, never 403.

## Web endpoints (session)

| Method and path | Body | Does |
|---|---|---|
| `PUT /agents/{id}/monitoring` | `{enabled}` | Monitoring on/off for one server |
| `POST /agents/monitoring/bulk` | `{ids: [], enabled}` | The same for several servers (those the user may configure) |
| `PUT /agents/{id}/alert-settings` | `{alerts_enabled, offline_after_sec\|null, mute_until\|null}` | Server alert settings |
| `GET /agents/{id}/services/rows` | | Services of one server with their rule and switches |
| `PUT /agents/{id}/services/settings` | `{names: [], monitoring_enabled?, alerts_enabled?, down_after_sec?, missed_intervals?, mute_until?, category_override?, hidden?}` | Per-service settings |
| `GET/POST /agents/{id}/checks`, `PUT/DELETE /agents/{id}/checks/{checkId}` | `{name, type: http\|tcp\|tls_cert\|process, target, interval_seconds, timeout_seconds, failure_threshold, enabled, expected_status?, verify_tls?, warn_days?, max_latency_ms?}` | App checks |
| `POST /agents/{id}/requests` | `{operation: monitoring.restart, scope: all\|collector\|services, collector?, category?}` | Restart monitoring (also the other request operations) |
| `GET /agents/alerts` | `?status=open\|recent&server=&workspace=&kind=&severity=` | Alerts list |
| `POST /agents/alerts/{alertId}/acknowledge\|resolve` | | Alert actions |

## API (person API keys, `/api/v1/agents`)

| Method and path | Does |
|---|---|
| `POST /api/v1/agents` | Register an agent for a system |
| `POST /api/v1/agents/{id}/token` | Mint the agent token (also service account keys) |
| `POST /api/v1/agents/{id}/revoke` | Revoke; open alerts are resolved |
| `GET /api/v1/agents/{id}/status` | The console's view of the agent |
| `GET /api/v1/agents/{id}/services` | Service heartbeat of one server |
| `GET\|PUT /api/v1/agents/{id}/agent-config` | The agent config the console manages |
| `PUT /api/v1/agents/{id}/monitoring` | `{"enabled": bool}`: monitoring on/off |
| `POST /api/v1/agents/{id}/requests`, `GET .../requests/{uuid}` | Requests |

Every change is recorded in the agent audit log (`agent_audit_log`) and the activity log.

## Settings (Site Settings > Agents)

`channel_mode`, `heartbeat_interval_sec`, `services_interval_sec`, `delayed_after`,
`offline_after`, `service_missed_intervals`, `service_down_after_sec`, `notify_repeat_minutes`,
`auto_recover_collectors`, `auto_recover_after_min`, `service_heartbeat_system`,
`service_heartbeat_application`, `notify_*`, and the retention days.
