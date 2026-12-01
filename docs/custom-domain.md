# Custom domain and HTTPS

Open the console on your own domain or subdomain (for example
`https://atglance.acme.com`), with or without HTTPS. You set it up after
installation. The installer does not ask for a domain, and a default install
publishes only ports 8000 and 8002.

## Addresses that always work

| Address | Notes |
|---|---|
| `http://<server IP>:8000` | Always works and is never redirected. Use it to fix a wrong setting. |
| `http://atglance.internal:8000` | Works once the name points to the server (DNS or hosts file). Never redirected. |
| `http(s)://atglance.internal` | With the built-in proxy. HTTPS uses the built-in CA. |
| `http(s)://<your domain>` | After you set the domain on the Site tab. |

Each address has its own login session.

## 1. Enable the plugin

Go to Admin Settings > Plugins, find **Custom Domain & HTTPS** in the list (or
search for "domain"), and click **Enable** (super admin only). Nothing changes on
the server yet. Click **Info** on the plugin to see the setup steps and the
proxy status.

## 2. Put a proxy in front

**VM / Docker Compose (built-in proxy):**

1. Check that ports 80 and 443 are free:
   `sudo ss -ltn '( sport = :80 or sport = :443 )'`. No output means both are free.
2. In the install folder (default `/opt/atglance`), run:
   `docker compose -f docker-compose.yml -f docker-compose.domain.yml up -d`.
   If a port is taken, set `HTTP_PORT` or `HTTPS_PORT` in `.env` first. If you
   don't, Docker stops with "port is already allocated".
3. Open `http://<server IP>` (port 80) once. The plugin status changes to
   "Built-in proxy detected".
4. To undo it, run `docker compose up -d`, without the second file.

The built-in proxy is Caddy, shipped inside the app image. Since 2.3.0 it always
runs: host port 8000 is its console listener (container port 8080, plain HTTP,
never redirected, 12 MB request limit), and `docker-compose.domain.yml`
additionally publishes its domain listeners on ports 80 and 443. If Caddy fails
to start, the app container is reported unhealthy and port 8000 does not answer;
check `docker logs ce-atglance-app`.

**A web server or panel on the same host** (nginx, aaPanel, Plesk, Apache) that ends HTTPS
and forwards the domain to `http://127.0.0.1:8000`: no overlay is needed. The proxy must send the
`Host` and `X-Forwarded-Proto` headers, otherwise the HTTPS page loads without styles and the login
form does nothing (the browser blocks `http://` links on an HTTPS page as mixed content). nginx, in
the site's `location /` block:

```nginx
proxy_pass http://127.0.0.1:8000;
proxy_set_header Host $host;
proxy_set_header X-Forwarded-Proto $scheme;
```

aaPanel's reverse proxy template does not send `X-Forwarded-Proto`: add the line in the site's
proxy config file. Apache: `ProxyPreserveHost On` and `RequestHeader set X-Forwarded-Proto "https"`.
Console 3.0.0 and later pass the header on (older consoles replaced it with `http`). Then choose
"Handled by my platform" in step 3.

**AWS ECS:** set up an ALB listener on 443 with an ACM certificate, forwarding
to container port 8080 (the built-in proxy, with the 12 MB request limit). The
atglance CLI still needs port 8002 (Kong); route it
separately.

**Azure Container Apps:** set the ingress target port to 8000, and add a custom
domain with a managed certificate.

**Kubernetes:** create an Ingress to service port 8000, with cert-manager for
TLS.

For these three platforms, choose "Handled by my platform" as the HTTPS option
in step 3. Also set `ATGLANCE_TRUSTED_PROXIES` in the app environment to the
load balancer's subnet, for example `127.0.0.1,::1,10.0.0.0/8`. Without it,
the console ignores the load balancer's `X-Forwarded-*` headers: it does not
see HTTPS, does not redirect, and the Plugins card warns with the proxy's
address.

## 3. Set the domain

Go to Admin Settings > Site > **Access URL**:

- **Domain:** any domain or subdomain, without `http://` and without a port.
  Avoid `.local`, which is reserved for mDNS; use `.internal` or `.lan`.
- **Server IP:** the address users' machines reach the server on. It is used
  for the DNS record the page shows.
- **HTTPS:**
  - **Off:** plain `http://`.
  - **Automatic certificate** (built-in proxy): Caddy gets the certificate on
    the first HTTPS visit and renews it by itself.
    - A public name reachable from the internet gets a Let's Encrypt
      certificate.
    - Any other name, such as `.internal` or an internal-only subdomain, gets a
      certificate from the built-in CA. Download the CA certificate from the
      Site tab and trust it once on each machine.
  - **Use my own certificate** (built-in proxy): upload a PEM certificate (with
    its chain) and key, or a `.pfx`/`.p12` file.
    - The upload is refused if the key does not match, the certificate does
      not cover the domain (the exact name or a one-level wildcard), or it has
      expired.
    - To renew, upload again. New connections use the new certificate within
      seconds.
    - The console warns 30 days before the certificate expires.
  - **Handled by my platform:** the load balancer or ingress does TLS.

  The two built-in options unlock once the built-in proxy has been detected.

Then create the DNS record the page shows (`<domain>  A  <server IP>`). Use
**Check DNS** to confirm it; that check uses the server's DNS view. To test on
one machine first, add the hosts-file line the page shows.

## How it works

- **Changes apply at request time.** The app decides everything when a request
  arrives. Changing the domain, HTTPS mode or certificate needs no restart.
  - When the domain or HTTPS mode changes, the app touches
    `storage/caddy/reload`, and the built-in proxy restarts itself within about
    5 seconds. Caddy serves a certificate it already holds before asking the
    app, so the restart is what switches it over.
- **Redirects.** Only the configured domain is redirected to HTTPS: `302`, GET
  and HEAD only, and only for requests that came through a proxy. IPs,
  `localhost`, `atglance.internal` and direct hits on port 8000 are never
  redirected.
- **Session cookie.** It is host-only and marked `secure` only on HTTPS
  requests.
- **`APP_URL`.** Saving the domain sets `APP_URL`, which emails and background
  jobs use. Disabling the plugin sets it back to `http://<server IP>`.
- **How the built-in proxy talks to the app:**
  - Before it issues a certificate, it asks
    `/api/internal/domain/tls-allowed`, which allows only the configured domain
    and `atglance.internal`.
  - It gets the uploaded certificate from `/api/internal/domain/certificate`.
  - Both endpoints answer only Caddy itself: local requests without
    `X-Forwarded-For` or `X-AtGlance-Proxy` headers.
  - Caddy also answers `404` for `/api/internal/*` from outside.
- **Trusted proxies:** only `127.0.0.1` and `::1` (the built-in proxy) by
  default, so no client can forge its IP with `X-Forwarded-For`. A platform
  load balancer is added with `ATGLANCE_TRUSTED_PROXIES` (comma-separated
  IPs or CIDRs; it replaces the default, so keep `127.0.0.1,::1` in it).
  API calls through Kong arrive from the gateway's container IP; to see real
  client IPs there, see "Client IPs behind Kong" in [api-gateway.md](api-gateway.md).
  Redirects happen only for requests from a trusted proxy.
- **A proxy in front of host port 8000** (a host nginx or a load balancer that ends TLS and
  forwards to port 8000): the built-in proxy passes on the `X-Forwarded-Proto`, `-Host` and
  `-For` of requests from private addresses (`private_ranges`, which includes the Docker
  bridge gateway), so the console builds `https://` links and secure cookies. Without that,
  browsers block the CSS and the login form of the HTTPS page as mixed content. Other ranges:
  `ATGLANCE_FRONT_PROXIES` (space-separated CIDRs) in the app environment.
- **Saving the domain applies at once.** The app reads `APP_URL` from the
  database when it boots, and saving restarts the queue worker.
- **Storage.**
  - Settings live in `admin_settings`: `domain_plugin_enabled`,
    `site_domain_alias`, `site_domain_alias_ip`, `site_https_mode`,
    `custom_cert` (encrypted with `APP_KEY`), and `proxy_seen`.
  - Certificates and the built-in CA live in `storage/caddy/` on the
    app-storage volume.

## Not supported

- Wildcard certificates from Let's Encrypt, and Let's Encrypt for internal-only
  names. Both need a DNS-01 challenge with DNS provider credentials. Upload
  your own certificate instead, or use a platform proxy.
- More than one domain at a time.
- Kong (port 8002) behind the domain. The CLI port is fixed.
