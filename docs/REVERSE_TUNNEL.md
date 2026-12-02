# Reverse tunnel (Remote Tunnel)

For hosts that **cannot reach the console**: private VMs behind a bastion, a data centre without a route
back, or a console that has no address the hosts can use (for example a console on a laptop or in a
private network). The console reaches the hosts (Direct with a bastion hop, Agent Tunnel, ...), so it
logs in to each host over SSH, keeps that connection open, and forwards ports on the host's loopback to
itself.

```
tunnel service ── SSH (profile + hops, keepalive) ──> host
                  remote forwards on the host (like ssh -R):
                    127.0.0.1:8002 ──> gateway:8002   atglance CLI and agents (Kong)
                    127.0.0.1:8000 ──> app:8080       web console and API (optional)
```

The `atglance` CLI and the agent on the host then use `http://127.0.0.1:8002`: registration, checks, sync,
backups and live monitoring (the agent derives `ws://127.0.0.1:8002/agent/v1/connect` from that address).

- **Nothing installed** in the remote network and **no inbound port** on either side.
- **Only the host itself** can use the forwarded ports (bound to `127.0.0.1`). No `GatewayPorts` change is
  needed in `sshd`.
- **Fixed destinations:** only the console's API gateway and, if enabled, the web console. Never anything
  else in the console network (`TUNNEL_CONSOLE_AGENT`, `TUNNEL_CONSOLE_UI`, as for Console access).
- **Kept connection:** SSH keepalives every 30 s. After a drop, a new login after 5 s, up to 60 s between
  attempts. SSH certificate logins get a new 5-minute certificate on each login.
- **Licence:** needs Remote Tunnel. Turning the plugin off, or a licence without it, closes every reverse
  tunnel within 30 seconds.

## Set it up

1. **Site and profile.** A Site with a connection profile that reaches the host, for example **Direct** plus
   an **SSH bastion** hop ([tunnel-setup-azure-aws.md](tunnel-setup-azure-aws.md)). The host's SSH port must be in the profile's
   allow-list (`10.20.1.0/24` port `22`).
2. **SSH login.** On the profile page, **Target logins**: an SSH login for the host: an SSH certificate from
   the console CA (recommended), an SSH key, or a password.
3. **Add the host.** Site page › **Reverse tunnel** › **Add a host**:
   - connection profile and SSH login;
   - host address (private IP) and SSH port;
   - the port on the host for the CLI and agent (default 8002);
   - optional: the web console, on another port (default 8000).
4. **Wait for Connected.** The tunnel service picks it up at its next bootstrap (within 30 seconds). The
   first connection pins the host's SSH key.
5. **Run the commands** shown under the host (open a terminal on it from the profile page, or SSH in):

   ```bash
   sudo atglance login --server http://127.0.0.1:8002
   sudo atglance system register --ip 10.20.1.6
   sudo atglance agent install && sudo atglance agent start
   ```

   `--ip` records the host's real address; through the tunnel the console would see `127.0.0.1`.

The host appears under **Systems** and, with the agent, under **Servers**.

## Status

The Reverse tunnel tab shows each host's status, updated every 15 seconds:

| Status | Meaning |
|---|---|
| Waiting for the tunnel service | Added or turned on; not picked up yet, or the tunnel service restarted |
| Connecting | Logging in, or waiting before the next attempt |
| Connected | The forwards are open on the host |
| Error | The last attempt failed; the message names the step (hop, login, port) |
| Off | Turned off on this tab |

It also shows the traffic and connections through the forwards.

## Errors

| Message | Fix |
|---|---|
| `hop 1 (bastion …): host key SHA256:… not confirmed yet` | Confirm the bastion's key on the profile's Hops tab |
| `SSH login failed` | Wrong login for the host; check the Target login (user, key, password, or the CA trusted with `TrustedUserCAKeys`) |
| `the target's SSH host key changed` | The host was rebuilt: reset its key under Target logins › Pinned SSH host keys |
| `the host refused port 8002 on 127.0.0.1` | The port is in use on the host, or `sshd` has `AllowTcpForwarding no` (or `PermitListen` that excludes it). Choose another port, or allow forwarding |
| `target not in the profile's allow-list` | Add the host's network and SSH port to the profile's allow-list |

## Security

- The tunnel service holds the logins only in memory; the console sends them in its signed bootstrap.
- Each host can reach only the fixed console endpoints, and only from its own loopback.
- Adding, turning off and removing hosts is recorded in the activity log (`tunnel.reverse_*`); the first host
  key seen is pinned (`tunnel.host_key_pinned`).
- An SSH certificate from the console CA allows port forwarding (`permit-port-forwarding`); restrict it on the
  host with `PermitListen 127.0.0.1:8002` in `sshd_config` if you want to limit it to that port.
