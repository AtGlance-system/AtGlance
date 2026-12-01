# Web console

What the console's administration pages do: branding and public pages, plugins, the custom domain,
users and service types. Agent Monitoring and Remote Tunnel have their own guides
([AGENT_MONITORING.md](AGENT_MONITORING.md), [REMOTE_TUNNEL.md](REMOTE_TUNNEL.md)).

## White-label and Public Pages

The **Site Configuration** tab (`/admin/settings?tab=site`) holds the organization's profile:

- **Organization name**: it replaces "AtGlance" in the page title, headers, welcome text, logo alt text, and page titles. "AtGlance" is the fallback when no name is set.
- **Organization logo**: uploaded to the `public` disk (`storage/app/public/branding/`) and served through `GET /site-logo/{path}`. It is used in the sidebar and as the favicon. It can be removed.
- **Site description**: shown under the welcome title on the home page.
- **Public pages**: About (Markdown), Features (one per line, `Title: description`), FAQ (question and Markdown answer rows), Support (contact person, email, phone, hours, request guide link, Markdown steps), Contact (on/off and Markdown intro).

Each page with content is served at `/about`, `/features`, `/faq`, `/support` or `/contact` and listed in the home page **Quick Links**. A page with no content returns 404 and is not listed. Markdown is rendered with raw HTML stripped and unsafe links removed.

The footer is not white-labelled. It always shows "© AtGlance" and links to the AtGlance product pages (https://atglance.live/about, /contact, /faq).


## Custom Domain & HTTPS

- **Plugins tab** (`/admin/settings?tab=plugins`): a scrolling list with a search box at the top. Each plugin is one bar with its icon, name, a one-line summary, an Enabled/Disabled badge, its action button, **Info** and **Enable/Disable** (super admin only). A dot next to the name means the details need attention.
  - **Info** opens the plugin's details below its bar. `?plugin=<key>` opens one directly, for example `?tab=plugins&plugin=custom-domain`.
  - Plugins include **Custom Domain & HTTPS**, **SSO Login**, **S3 Storage**, **MCP Server (AI tools)** and **Google Drive**, and with a licence **NFS Storage**, **Azure Storage**, **Remote Tunnel** and **Agent Monitoring**. S3 Storage works like SSO Login: enabling it shows the **S3 Configuration** tab (super admin); S3 is in use once the bucket and keys are saved there. Disabling is refused while files are still stored in S3 (move them back with the Migration tab first). Installs that already used S3 keep the plugin on. SSO Login is switched on and off here (super admin); providers are set up on the **SSO Configuration** tab, which only appears while the plugin is enabled (`?tab=sso` falls back to Plugins). Disabling SSO also turns email registration back on, so users are never left without a way to sign up or reset a password.
- **Custom Domain & HTTPS plugin**: the action button is "Set the domain on the Site tab" once it is enabled. Its details show:
  - Setup steps for VM (the built-in proxy), ECS, Azure Container Apps and Kubernetes.
  - The detected proxy status.
- **Site Configuration tab**: the **Access URL** section, with domain, server IP, the HTTPS option, certificate upload, Check DNS, and the DNS and hosts-file lines to copy.
  - It is greyed out until the plugin is enabled.
  - Admins (101) see it read-only.
- **Info tab**: shows the access URL, server IP and HTTPS option.

See [custom-domain.md](custom-domain.md).

## Users (`/admin/users`)

One list of everyone the admin may see (super admin: every user; admin: users of the workspaces
they manage and admins of their workspaces, never super admins), with summary tiles (Super admins,
Admins, Users, Inactive), role filters (`?role=superadmin|admin|user|inactive`), search by name or
email (`?q=`), role and status badges, last sign-in, and **Open** for the user's profile. Your own
row links to Settings.

**Add user** opens a side panel: choose the role as a card (User, Admin, and, for a super admin
only, Super admin), the details, and the workspace (not for a super admin, who manages every
workspace).

Super admins: an install can have more than one. Only a super admin can make
someone super admin or take the role away, on Add user or on the user's profile, and must enter
their own password (`current_password`). Your own role and status are not changed on this page.
The last active super admin cannot lose the role or be deactivated. Changes are logged
(`account.super_admin_added`, `account.super_admin_removed`).

## Service types (`/configuration-backups`)

Every service is **Application** (what the host runs: web servers, databases, containers, custom
units) or **System** (the operating system's own: systemd, ssh, cron, networking, package tools,
cloud and board helpers), with the source of that decision:

- `cli`: decided on the host by atglance (the unit's Debian package priority and location), sent
  as `service_category` with each upload;
- `console`: decided by the console from the service name, for uploads from older CLIs and services
  that existed before;
- `admin`: chosen by an admin on the service's versions page (Change to Application / System /
  Automatic); uploads never change it.

Configuration Backups and each system's Services page show a badge per service and filter chips
**All services / Application / System** with counts (`?category=application|system`).

## Workspace settings

The workspace page (`/admin/workspaces/{id}`) has tabs: General, Members, System Tags,
Vulnerability Checks, Backups and Notifications. Settings > Notifications lets each
member choose their workspace emails. See [workspace-settings.md](workspace-settings.md).
