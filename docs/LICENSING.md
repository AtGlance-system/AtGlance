# Licensing

The Management Console is licensed with a file, `atglance-LIC-<uuid>.atgl`, that a signed-in user
generates on atglance.live. The console checks the file on its own server with built-in public
keys. It never contacts atglance.live to validate a licence file, so it works without internet access.

- **Unforgeable:** only atglance.live can sign licences. The console holds only public keys, so it can
  check licences but never create them.
- **Bound to one console:** one licence works on one console (its **Installation ID**).
- **Checked offline, every request:** the stored file is verified again on every request, at container
  start and hourly (`php artisan license:verify`).

## Add a licence

1. Sign in on atglance.live, open **Licences**, create a licence and confirm it with the emailed
   5-digit code (flagged accounts also need admin approval).
2. In the console's setup wizard (licence step) or later in **Admin Settings > Licence**, choose one way:
   - **Licence key** (console with internet access): paste the key. The console calls atglance.live
     once with its Installation ID and stores the licence file it gets back. There is no later
     online check of that file.
   - **Licence file** (console without internet access): on atglance.live click **Licence file**
     on the licence, enter the console's **Installation ID** (shown in the wizard and on the
     Licence tab), download the `.atgl` and upload it within the window shown (5 to 180 minutes).
     The wizard previews customer, plan, limits, features and dates.

**The licence step is optional.** The installer and the setup wizard finish without a licence. Until one
is added (in **Admin Settings > Licence**), the console is **read-only**: you cannot create any user,
register any system, or create any API key or service account. Only sign-in, sign-out, the profile
setup and adding the licence work. An administrator who signs in without a licence is sent to the
Licence tab; other users see a "licence required" page.

## Expiry and renewal

- Banners appear 30, 7 and 1 days before expiry.
- After expiry the console is **read-only**: every write is refused, except sign-in, sign-out and the
  licence upload in **Admin Settings > Licence**. No data is deleted.
- To renew, use a new licence key or file in **Admin Settings > Licence** (your password is
  required). Renewal files also have an activation window. The current licence stays in place if the
  new one is refused.

The licence is stored on the `app-storage` volume (`storage/app/license/`): the file itself, an
activation record and a clock record, both signed with a key derived from `APP_KEY`. Back up
`APP_KEY` with the volume.

### Upgrading from licence keys (consoles 2.2 and earlier)

Consoles up to 2.2 kept the licence key and checked it online. From 2.3 on, the console needs the
licence file: after the update it is read-only until an admin enters the licence key again in
**Admin Settings > Licence** (with internet access; the key is activated once and the file is stored)
or uploads a licence file. Consoles on 2.3 or 2.4 keep their licence when they update to 3.0.0.

## Limits

The console enforces the limits of the active licence on the server (web and API), never only in
the UI. The values come only from the verified file.

| Limit | What counts | Refused | Code |
|---|---|---|---|
| `max_nodes` | registered systems with status `active`. Deregistered (inactive) systems do not count | registering a node, reactivating one. Replacing a node does not add one | `NODE_LIMIT_REACHED`: "Node limit reached (X/Y). Upload a license with a higher node limit." |
| `max_users` | every user account, all roles. Service accounts do not count | creating a user, registering, first SSO sign-in | `USER_LIMIT_REACHED`: "User limit reached (X/Y). Upload a license with a higher user limit." |

`0` means unlimited. Admin Settings > Licence shows nodes and users as used / limit, in warning
colour from 80 % and at 100 %.

**Lower limits after a renewal.** If a new licence allows fewer nodes or users than exist, nothing
is deleted or disabled. The console shows an "over the licence limit" banner and refuses new nodes
or users until usage is within the limit (deregister nodes or delete users) or a licence with
higher limits is uploaded.

## Free and premium features

| Tier | Features | In the console |
|---|---|---|
| free | Systems and configuration backups, users and roles, workspaces, API keys, service accounts, SSO, AI connect, MCP server, custom domain, S3 backup, backup and restore (including Google Drive), notifications, activity log | Always enabled with an active licence |
| premium | `nfs_storage` (NFS Storage), `azure_storage` (Azure Storage), `remote_tunnel` (Remote Tunnel, console 3.0.0+), `agent_monitoring` (Agent Monitoring, console 3.0.0+) | Enabled when the licence grants it: through the Premium Features bundle, or one by one |

- **Premium Features bundle:** enables every premium feature this console version knows, including
  premium features added in later console versions, without a new licence.
- **Individual grants** (custom licences, for example NFS Storage only) enable only those features.
- Without a feature in the licence, its pages show the upgrade page, its APIs answer 403
  `FEATURE_NOT_LICENSED`, its jobs do not run and its menu item is locked. Its data is kept.

Admin Settings › Licence lists "Free features (included)" and a **Premium Features** section with each
premium feature as Enabled or Not licensed. Free modules are still turned on and off in
Admin Settings › Plugins.

## Troubleshooting

| Code | Meaning | What to do |
|---|---|---|
| `E_FORMAT` | The file is truncated or its layout is wrong | Download the file again; upload it without opening or converting it |
| `E_MAGIC` | Not an `.atgl` file | Upload the `.atgl` file from atglance.live, not another file |
| `E_VERSION` | File format newer than this console | Update the console |
| `E_KEY_ID` | The file was signed with a key this console does not know | Update the console |
| `E_DECRYPT` | The file was changed or damaged | Download it again. Transfer it as binary (no FTP ASCII mode, no line-ending conversion) |
| `E_SIGNATURE` | The signature does not match | The file was not issued by atglance.live; generate a new one |
| `E_PAYLOAD` | Content malformed | Generate a new file; report it if it repeats |
| `E_PRODUCT` | The licence is for another product | Generate a Management Console licence |
| `E_ISSUED_FUTURE` | The file is dated more than 10 minutes ahead of this server's clock | Set the server's date, time and time zone correctly (NTP) |
| `E_ACTIVATION_WINDOW` | The activation window of the file has passed | Generate a new file and upload it right away |
| `E_EXPIRED` | The licence has expired | Renew on atglance.live and upload the new file |
| `E_MIN_VERSION` | The licence needs a newer console | Update the console |
| `E_INSTALL_ID` | The file is bound to another installation | Generate a file with this console's Installation ID |
| `E_CLOCK` | This server's clock is more than 24 hours behind the latest time the console recorded | Correct the clock. Activation stays refused until the clock has caught up |
| `E_RECORD` | The activation record was edited, is missing, or does not match the licence file | Upload the licence file again in Admin Settings > Licence |
| `E_NO_LICENSE` | (API responses) no licence is installed | Add one in Admin Settings > Licence |
| Licence key: "could not resolve atglance.live (DNS error)" | The container cannot resolve the licence server's name | Check the DNS of the Docker host (`/etc/resolv.conf`, Docker's `dns` setting) |
| Licence key: "connection … was refused or could not be opened" | Firewall, no outgoing internet, or a wrong `ATGLANCE_LICENSE_API_URL` | Allow HTTPS (443) to atglance.live, or use a licence file |
| Licence key: "did not answer in time" | Slow or filtered network (each attempt waits up to 12 s) | Try again; check the firewall or proxy |
| Licence key: "TLS/certificate error" | The server's clock is wrong, or an HTTPS-inspecting proxy replaces the certificate | Set the clock (NTP); trust the proxy's CA or bypass it for atglance.live |
| Licence key: "temporarily unavailable (HTTP 5xx)" / "too many licence checks (HTTP 429)" | atglance.live is briefly down or rate-limits this console | Wait and try again. A key already activated keeps working |
| Licence key: "Could not reach atglance.live" | Any other network failure (the log names the cause) | Run the connection test; use a licence file without internet access |
| Licence key: "already in use by another Management Console" | One licence = one console | Create a new licence on atglance.live for this console |
| `NODE_LIMIT_REACHED` | The active nodes reached `max_nodes` | Deregister nodes you no longer use, or upload a licence with a higher node limit |
| `USER_LIMIT_REACHED` | The users reached `max_users` | Delete users you no longer need, or upload a licence with a higher user limit |

**Offline revocation.** A licence file is checked offline, so atglance.live cannot revoke a file that
was already downloaded: it works until it expires.

### Licence key cannot reach atglance.live

The console calls atglance.live from the server (never from the browser), at
`ATGLANCE_LICENSE_API_URL` (default `https://atglance.live/api/licenses`):

- **Retries:** up to 3 attempts on connection errors and temporary answers (429, 502, 503, 504).
  Connect timeout 5 s, request timeout 12 s.
- **The real cause** is shown in the message (DNS, refused, timeout, TLS, HTTP status) and logged as
  `licence.api` in the console log. The licence key is never logged.
- **Grace period:** a licence key validated online without a file is re-checked daily. Network errors and
  temporary answers keep it active for 30 days after the last successful check; only a real refusal
  (wrong, revoked, expired, in use elsewhere) removes it. A licence file never needs atglance.live.
- **Connection test:** Admin Settings › Licence › Licence key › **Test connection to atglance.live**, or
  `docker exec ce-atglance-app php artisan license:diagnose`. It shows the licence server URL and any
  proxy variables, the DNS answer, the TCP connect time and an HTTPS request to the API without a key
  (HTTP 401 = reachable). Nothing is activated. It works while the console has no licence.

`docker exec ce-atglance-app php artisan license:verify` prints the current state and code. API clients
get `403 {"code": "E_...", "message": "..."}` for writes while the console is read-only.
