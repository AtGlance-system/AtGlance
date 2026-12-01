# Notifications

AtGlance notifies the people responsible for a workspace when something happens to its servers.

- The **super admin** (`rbac_id` 100) allows channels and sets their organization-level connection on the **Notification** tab (`/admin/settings?tab=notification`).
- **Workspace admins with the Admin role** (`rbac_id` 101 with `workspace_user.is_admin`) add **groups** for the workspaces they manage on the **Notifications** page (`/admin/notifications`, linked from the workspace's Notifications tab). A group is one channel, one target, and the events it receives. An email group can be a distribution list; a Slack, Teams or Telegram group is a chat channel.
- Workspace admins with the User role see the workspace's groups and settings read-only on the workspace's Notifications tab.
- On the workspace's **Notifications** tab, workspace admins with the Admin role choose which events the workspace sends at all, and which events members get by email by default.
- **Members** choose their own events under **Settings > Notifications**, per workspace. Until a member saves a choice, the workspace default applies.
- The super admin also manages **organization** groups, which receive org-wide events.

Example: the super admin sets SMTP on the Email Configuration tab and allows Email. The admin of the `ansible` workspace then adds a group "Ansible on-call" with the team's email addresses. Every host registered in `ansible` sends them an email.

## Channels

| Channel | Super admin sets | Group target |
|---|---|---|
| Email | SMTP on the Email Configuration tab (check it there with **Send test email**, which uses the saved settings) | Email addresses, comma separated |
| Microsoft Teams | Allow | Teams channel webhook URL from the Workflows template "Send webhook alerts to a channel", https. Not for private channels; about 28 KB per message |
| Slack | Allow | Slack incoming webhook URL, `https://hooks.slack.com/...` (one channel per webhook) |
| WhatsApp (SimpleFloww) | Not available yet: waiting for the provider's API details | — |
| n8n | Allow; optional Header auth (name, value) and/or Basic auth (user, password), matching the Webhook node | n8n **Production** URL (the workflow must be active) |
| Telegram | Allow; bot token from @BotFather; optional "Send silently" (`disable_notification`) | Chat ID (e.g. `-1001234567890`) or `@channel`; the bot must be in the chat (an admin in channels) |
| Webhook | Allow; optional signing secret | Webhook URL (http or https) |
| SMS (Mailchimp Transactional) | Allow; API key; approved sending number (E.164); consent type (`recurring` default, `recurring-no-confirm`, `onetime`) | Phone numbers in E.164, comma separated |

A channel can be used only when it is allowed and its required settings are complete. The Notification tab lists the channels on the left ("Ready", "Setup needed", "Off", "Coming soon") and, for the open channel, the official guide link, the organization setup steps, the fields, and the steps for a workspace group's target with an example.

SMS uses the request body from Mailchimp's "Send your first SMS" guide:
`POST https://mandrillapp.com/api/1.1/messages/send-sms` with `{"key": ..., "message": {"sms": {"text", "to", "from", "consent"}}}`.
Earlier versions sent `message.{to, from, text}` to `api/1.0` without `consent`.

## Events

| Event | Scope | Sent when |
|---|---|---|
| `system.registered` | Workspace | A host is registered in the workspace |
| `system.reactivated` | Workspace | A host in the workspace is reactivated (facts: Actor, Original owner) |
| `system.deregistered` | Workspace | A host in the workspace is deregistered (facts: Actor, Original owner) |
| `system.assigned_to_service_account` | Workspace | A host is moved from a person to a service account |
| `service_account.created` | Workspace | A workspace service account is created |
| `service_account.disabled` | Workspace | A workspace service account is disabled |
| `service_account.grant_added` | Workspace | An organization service account is given access to the workspace |
| `service_account.grant_removed` | Workspace | An organization service account loses access to the workspace |
| `service_account.key_expiring` | Workspace | A key of a service account with access here expires in 15, 7, 3, 2, 1 or 0 days |
| `service_account.key_expired` | Workspace | A key of a service account with access here expired |
| `service_account.key_revoked` | Workspace | A key of a service account with access here was revoked |
| `api_key.expiring` | Workspace | A person's key used by a host in the workspace expires in 15, 7, 3, 2, 1 or 0 days |
| `config.uploaded` | Workspace | The CLI uploads a config file for a host in the workspace |
| `config.upload_failed` | Workspace | The console could not save an upload for a known host |
| `ai.issues_found` | Workspace | An AI review (manual or automatic) ends with status `error` or `warning` |
| `workspace.backup_succeeded` | Workspace | A workspace backup is saved (`backup:workspace` or Run now) |
| `workspace.backup_failed` | Workspace | A workspace backup fails |
| `workspace.restore_succeeded` | Workspace | A workspace backup is restored into the workspace (facts: Backup, Storage, By) |
| `workspace.restore_failed` | Workspace | A workspace restore fails (the snapshot is put back) |
| `workspace.member_added` | Workspace | A user or workspace admin is added to the workspace |
| `workspace.member_removed` | Workspace | A member is removed from the workspace |
| `backup.succeeded` | Organization | `backup:config` or `backup:database` (or Run now) saves a backup |
| `backup.failed` | Organization | A scheduled backup fails |
| `restore.succeeded` | Organization | A database, configuration or portal backup is restored (Backup & Restore) |
| `restore.failed` | Organization | A restore in Backup & Restore fails |
| `organization.workspace_backup_failed` | Organization | A backup of any workspace fails (also sent to that workspace as `workspace.backup_failed`) |
| `organization.workspace_restore_failed` | Organization | A restore of any workspace fails (also sent to that workspace as `workspace.restore_failed`) |
| `organization.service_account_created` | Organization | An organization service account is created |
| `organization.service_account_disabled` | Organization | An organization service account is disabled |
| `organization.service_account_key_expiring` | Organization | An organization service account key expires in 15, 7, 3, 2, 1 or 0 days |
| `organization.service_account_key_expired` | Organization | An organization service account key expired |
| `organization.service_account_key_revoked` | Organization | An organization service account key was revoked |
| `organization.service_account_owner_missing` | Organization | A service account lost its owner (the owner left) |
| `organization.user_keys_revoked` | Organization | A user was deactivated, deleted or moved, and their API keys were revoked |
| `organization.user_key_expiring` | Organization | A person's API key expires in 15, 7, 3, 2, 1 or 0 days |
| `security.force_lockout` | Organization | An account is locked due to repeated failed force actions (deregister, reactivate) |
| `gdrive.reconnect_needed` | Organization | Google refuses the Google Drive access (revoked, expired, client changed): connect again ([GOOGLE_DRIVE.md](GOOGLE_DRIVE.md)). Sent once |
| `gdrive.quota_low` | Organization | The Google Drive has less than 10% free, or less than twice the newest backup. Sent once until there is room again |
| `tunnel.connector_offline` | Organization | A Remote Tunnel connector stops reporting (premium, [REMOTE_TUNNEL.md](REMOTE_TUNNEL.md)) |
| `tunnel.site_down` | Organization | No connection profile of a Site is up any more |
| `tunnel.ipsec_down` | Organization | An IPsec tunnel that was up goes down |
| `tunnel.ipsec_flapping` | Organization | An IPsec tunnel went down 3 times within an hour (sent once an hour) |
| `tunnel.cert_expiring` | Organization | A Remote Tunnel CA or IPsec gateway certificate expires in 30, 7, 1 or 0 days |
| `workspace.tunnel_alert` | Workspace | Any of the Remote Tunnel alerts above, for a Site that belongs to the workspace |

Organization-level groups (`workspace_id` empty) are install-wide: only the super admin, who manages every organization, sets them up, and they receive the organization events of all organizations on this install.

Both Backups tabs (Site Settings > Backup & Restore for the super admin, and each workspace's Backups tab) have a **Notifications** card: one row per backup and restore event, failures first, and one switch per notification group of that scope. Saving it changes only those events on the groups. For a workspace it needs the Notifications permission, and an event a group is switched on for is also turned on for the workspace. The card warns when nobody (no enabled group, no member) is told about a failure.

Restore notifications came in 2.3. On upgrade, groups subscribed to `workspace.backup_failed` also get `workspace.restore_failed`, and organization groups subscribed to `backup.failed` also get `restore.failed`, `organization.workspace_backup_failed` and `organization.workspace_restore_failed`.

Until 2.1.2, reactivations were sent as `system.registered`. Groups subscribed to `system.registered` were subscribed to `system.reactivated` on upgrade, so they keep receiving them.

Expiry notices go out once per key and notice day, from the daily `atglance:credentials-sweep` (06:10) or when the CLI calls `POST /api/v1/credentials/expiry-notice`. The days come from the `sa_expiry_notice_days` setting (default `15,7,3,2,1,0`). Personal alerts (Settings > Preferences, **API keys**) go to the owner of the key or service account; the "Your API keys were revoked" alert is always sent. Key expiry notices (personal and service account) read `atglance key expires in <D> days: <personal key|service account key> "<key name>" for system <system name> (owner <owner name>)`, or `expires today` on the day itself; ` for system ...` is left out when no system is known, and the owner reads `no owner` for a service account without one. Facts: Key (name and last 4), Type, System (when known), Owner (name and email), Days left, Expires (date). No notice contains a key, only its name and last 4 characters.

Workspace events go to the groups of the host's workspace, and are sent only when the workspace has the event turned on (all are on until the Notifications tab is saved). Hosts with no workspace send nothing. Organization events go to organization groups.

Workspace events are also emailed to members who want them (when the Email channel is allowed). This is one message with the members in Bcc. Addresses that an email group already received are skipped.

System events cover every API path (register, deregister, force, reactivate).


## Delivery

- Messages are sent immediately, in the request or command that triggered the event. They are not queued.
- Each HTTP call has a 5-second timeout.
- A failure is logged and saved on the group (`last_status`, `last_error`). It never fails the API call or the backup.
- The Notifications page has two panes: on the left **Overview** (every event of the scope and the groups that receive it; a failure nobody receives is marked "Nobody"), one entry per group with its state (On, Off, Last send failed, Channel not allowed) and **Add group**; on the right the open pane. A group's pane shows its last delivery, **Send test**, **Delete**, its settings (enabled, name, target) and its events in sections (Systems, Configuration files and AI checks, Backups and restores, Members, Service accounts, API keys, NFS Storage, Security) with All / None. `?group=<id>` (or `overview`, `add`) opens a pane; saving a group returns to its pane.

## Webhook and n8n payload

```json
{
  "event": "system.registered",
  "title": "System registered: web-01",
  "text": "System registered: web-01\nOrganization: Acme Ops\nSystem: web-01\n...",
  "facts": {"Organization": "Acme Ops", "System": "web-01", "Workspace": "ansible", "IP address": "10.0.0.5", "OS": "linux ubuntu 24.04", "Status": "active"},
  "data": {"system_id": 626821015, "status": "active", "workspace_id": 4},
  "sent_at": "2026-09-26T10:00:00+00:00"
}
```

Webhook requests carry these headers:
- `X-AtGlance-Event: <event>`
- `X-AtGlance-Signature: sha256=<hex HMAC-SHA256 of the raw body with the signing secret>`, sent only when a signing secret is set.

To verify a request, compute the HMAC of the raw request body and compare it with the header.

## Security

- Group targets (webhook URLs, chat IDs, emails, phone numbers) and channel secrets are encrypted at rest.
- Secrets are removed from saved error messages.
- Webhook and n8n URLs can point anywhere the server can reach, including internal addresses. Only admins can set them.
