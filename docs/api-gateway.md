# API gateway (Kong, port 8002)

The console runs a Kong gateway in its own container, `ce-atglance-gateway`, on host port **8002**
(`GATEWAY_PORT`). It runs in DB-less mode with its configuration built into the
`ce-atglance-gateway` image, so there is nothing to configure on the host.

## What goes through it

| Path | Goes to | Used by |
|---|---|---|
| `/api/v1/*` | The console API (same path on port 8000) | The `atglance` CLI on your servers, scripts with an API key |
| `/agent/v1/connect` | The agent gateway (with `docker-compose.agents.yml`) | `atglance` 3.x agents (Agent Monitoring), for example through a reverse tunnel on `127.0.0.1:8002` |
| `/mcp` | The MCP server (`ce-atglance-mcp`) | AI clients, each with its own API key ([mcp.md](mcp.md)) |
| `/api/mcp/*` | The console's read-only MCP API | The MCP server |
| `/files/upload`, `/files` and the other legacy routes | The console | Older CLIs |

- The CLI needs only a base URL: `http://<console-host>:8002` (or your HTTPS address in front of it).
  It logs out through port 8000 of the same host, so keep both ports reachable from your servers.
- Request bodies over 12 MB are refused with `413` before the console parses them, and the configuration
  upload routes are limited to 60 requests a minute per IP.
- Port 8002 is plain HTTP and the API key is in every request. Put HTTPS in front of it (a load
  balancer or reverse proxy) before you expose it outside your network.

## Client IPs behind Kong

Kong proxies to the app over the compose network, so by default the console sees Kong's container IP as
the client of every API request. Rate limits and the IPs in the activity log are then per gateway, not per
client. The app only trusts `X-Forwarded-For` from addresses in `ATGLANCE_TRUSTED_PROXIES` (default
`127.0.0.1,::1`, the built-in proxy; see [custom-domain.md](custom-domain.md)).

To see real client IPs, add Kong's Docker network to that list (it replaces the default, so keep the
loopback entries):

```bash
# Subnet of the compose network (project name "atglance")
docker network inspect atglance_default --format '{{(index .IPAM.Config 0).Subnet}}'
# e.g. 172.18.0.0/16, then in the app's .env (on the app-storage volume, /app/storage/.env):
ATGLANCE_TRUSTED_PROXIES=127.0.0.1,::1,172.18.0.0/16
# restart the app so it reads the value
docker compose restart app
```

- Kong adds the caller's address to `X-Forwarded-For`. If another proxy or load balancer sits in front of
  Kong, Kong must trust it too, or the app sees that proxy's address instead of the client's.
- Trusting the subnet trusts every container on that network; only put trusted containers on it.
- The subnet can change if the network is recreated; check it again after `docker compose down`.

## Troubleshooting

| Symptom | Check |
|---|---|
| CLI: `Connection refused` or a time-out | Port 8002 is closed between the server and the console host (firewall, security group) |
| CLI: HTTP 404 | The URL points at port 8000 or ends in `/api`. Use `http://<host>:8002` |
| `ce-atglance-gateway` not healthy | `docker logs ce-atglance-gateway`. It starts after the app is healthy |
| HTTP 413 | The request body is over 12 MB |
| HTTP 429 | A rate limit; wait a minute and try again |
