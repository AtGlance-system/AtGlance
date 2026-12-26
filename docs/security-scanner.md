# Security Scanner (console 4.0.0+, premium)

> **Not released yet.** Security Scanner comes with console 4.0.0, which is not released. The `latest` and
> `3.0.0` images do not have it.

Security Scanner finds misconfigurations and known vulnerabilities in the cloud accounts connected with Cloud
Connect (Azure, AWS, Google Cloud) and on the servers that run the atglance agent (CLI 4.0.0+). Every result is
a **finding** with evidence, a fix, compliance references and a history. The scanner only reads: it changes
nothing in your clouds or on your servers.

## Licence

Security Scanner is a premium feature with its own licence key, `security_scanner`. The **Premium Features**
bundle includes it. A licence that grants only Cloud Connect or Agent Monitoring does not.

Without the licence, the **Security** menu item opens an upgrade page, no scans run, and agents send no security
facts. Findings and settings are kept and come back when the licence is granted again.

## Who sees what

| Role | Findings |
|---|---|
| Administrator | Sees and manages every finding of the organization |
| Admin | Sees and manages the findings of the clouds and servers in their workspaces |
| User | Only where a workspace admin grants **See security findings** or **Suppress security findings and run scans** (Members tab, **Access**) |

A finding outside your workspaces is "not found", never "forbidden".

## Cloud scanning

A scan reads the security settings of one account (Azure subscription, AWS account, Google Cloud project) once,
then runs every check on that copy. Scans run:

- after each Cloud Connect inventory sync (on by default),
- on a schedule (every day by default; off, 6 hours to a week),
- when someone allowed to run scans selects **Scan now** on the Security page, or through the API.

The checks use the permissions of the Cloud Connect onboarding (files version 4.1.0 in
[`integrations/`](../integrations)). Tick **Security scanning** in the wizard (or pass `--security-scanning` to
the onboarding script) for the checks that need more than read access:

| Provider | Added by "Security scanning" |
|---|---|
| Azure | Security Reader |
| AWS | SecurityAudit |
| Google Cloud | `roles/iam.securityReviewer` and `roles/viewer` |

Without them the checks concerned show **MANUAL** with the permission they need; nothing fails. The Security
page also shows a compliance score per framework (CIS benchmarks for each provider).

## Server scanning

The atglance agent's `security` collector reads the server's security **facts**: the SSH server, firewall,
automatic updates, accounts and file modes, installed packages, listening ports, risky Windows services, and the
settings of nginx, Apache, MySQL/MariaDB, PostgreSQL, Redis, MongoDB and Docker. It never sends a password or
key. The console checks the facts offline: nothing leaves the console.

- The collector runs every 12 hours (Settings > Security Scanner) and at each agent start.
- On the server, `sudo atglance security scan` prints the same facts, and `sudo atglance security scan --send`
  sends them now.
- A section the agent could not read makes its checks **MANUAL**, with the reason.

### Known vulnerabilities

Installed packages are compared with a vulnerability database held in the console, for Debian, Ubuntu,
Raspberry Pi OS (as Debian), Alpine, Rocky Linux and AlmaLinux, plus the CISA list of known exploited
vulnerabilities. Choose the source in Settings > Security Scanner > **Vulnerability database**:

- **Offline bundle** (default, no internet needed). Upload a bundle in **Vulnerability data held**. Bundles
  are published every night on this repository's [`vulndb` release](https://github.com/AtGlance-system/AtGlance/releases/tag/vulndb),
  one per system ([vulndb/README.md](../vulndb/README.md)); check them against the release's `SHA256SUMS`.
  A bundle can be up to 500 MB: the page sends it in 8 MB parts and checks the size and the SHA-256 (paste it
  from `SHA256SUMS`) before the import. The settings page names each system your servers still need, links its
  bundle, and says "not published yet" when the release does not have it.
- **Online**: the console downloads the advisories of its servers' systems from the OSV feeds every 24 hours.
  **Download now** fetches them at once (needs internet access from the console).

Or build a bundle on a machine with internet access and copy it over:

```bash
sudo docker exec ce-atglance-app php artisan security:vulndb bundle /tmp/vulndb.jsonl.gz --ecosystem=Debian:12
```

## Alerts and notifications

New critical findings and findings with a known exploited vulnerability raise an **alert** (on by default). Alerts
go to the notification channels you choose in Settings > Security Scanner > **Notifications**
([notifications.md](notifications.md)).

## AI analysis (optional)

**Ask AI** explains findings, ranks them and plans fixes, from the Security page and from each finding. It is
**off by default**: until an administrator turns it on, nothing is sent to any model.

1. Put a random secret of at least 32 characters in `.env`:
   `ATGLANCE_SECURITY_AI_SECRET=$(openssl rand -hex 32)`.
2. Start the service:

   ```bash
   sudo docker compose -f docker-compose.yml -f docker-compose.security-ai.yml up -d
   ```

3. Settings > Security Scanner > **AI analysis**: turn it on and choose the model: **AI Connect** (the
   provider set in Settings > AI Connect), or a custom model (Vertex AI Gemini, Azure OpenAI, or a local
   OpenAI-compatible endpoint such as vLLM or Ollama). With a local model the service needs no internet access.

The service has no published port; only the console reaches it. The model reads findings through the console as
the person who asked, and only for that one question.

## Export to a SIEM (OCSF) and API

`GET /api/v1/security/findings/export.ocsf.json` returns the findings as OCSF 1.1.0 events, which Splunk,
Microsoft Sentinel, Elastic, QRadar and AWS Security Lake read without a custom parser. Use a personal API key
([api-keys.md](api-keys.md)) or a service account key ([service-accounts.md](service-accounts.md)):

```bash
curl -s -H "Authorization: Bearer $ATGLANCE_API_KEY" \
  "https://console.example.com/api/v1/security/findings/export.ocsf.json?status=open&severity=critical,high"
```

Settings > Security Scanner > **How to: export and API** shows the same call for your console, the filters and
the other API calls (findings, scans, compliance, servers, vulnerability data, alerts).

## Background jobs

Scans, vulnerability data downloads and Ask AI run on the console's `worker-long` and `worker-ai` containers
(in `docker-compose.yml`), so a long scan never holds up e-mails or Ask AI.
