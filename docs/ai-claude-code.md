# Claude Code for AI Connect

AI Connect can use Claude Code in headless mode (`claude -p`) as its AI provider. Everything that uses
AI Connect then works through Claude Code: the MCP chat (free-form answers), AI config reviews and
Vulnerability Checks.

Claude Code runs in an optional container, `ce-atglance-claude-code`
(image `atglance/ce-atglance-claude-code`, source `claude-code/`). It serves an OpenAI-compatible
`POST /v1/chat/completions` on the Docker network only. AI Connect calls it like any other
OpenAI-compatible provider.

```
console (AI Connect) ──POST /v1/chat/completions──▶ claude-code:8095 ──claude -p──▶ api.anthropic.com
```

## Set it up

1. Add the compose file and start the container:

   ```
   docker compose -f docker-compose.yml -f docker-compose.claude-code.yml up -d claude-code
   ```

2. In **Settings > AI Connect**, choose **Claude Code (headless)**. Keep the base URL
   `http://claude-code:8095/v1`. Model: `sonnet`, `opus`, `haiku` or a full model ID.
3. Key, one of:
   - an Anthropic API key (`sk-ant-api...`, from https://console.anthropic.com);
   - a Claude Code token (`sk-ant-oat...`): run `claude setup-token` on a machine where you are signed in
     to Claude Code;
   - nothing: then set `ANTHROPIC_API_KEY` or `CLAUDE_CODE_OAUTH_TOKEN` in `.env` for the container and
     recreate it.

   A key entered in AI Connect is stored encrypted like every AI Connect key and wins over the
   container's.
4. Press **Test connection**. The first answer takes a few seconds: Claude Code starts for each request.

**Which credential to use.** For a console that several people use, use an API key. A Claude
subscription token belongs to one person. Check Anthropic's terms before you let other people use it
through the console.

## What runs, and what it can do

Each request runs one `claude` process with:

| Setting | Effect |
|---|---|
| `--tools ""` | No built-in tools: no shell, no file access, no web access. Claude Code only writes text. |
| `--restricted` | No user, project or local settings files; no code-running tools. |
| `--strict-mcp-config` (none given) | No MCP servers. The MCP chat gives Claude Code the console's data itself, as the signed-in user, with the MCP settings applied. |
| `--disable-slash-commands`, `--no-session-persistence` | No skills or commands; nothing is saved between requests. |
| A new empty `HOME` and working folder | Deleted after the answer. |
| Prompt on stdin | Never on the command line. |
| Credential in that process's environment only | Never logged and never sent back; error messages are scrubbed of `sk-ant-...` values. |

The container runs as the unprivileged `node` user, with a read-only root file system, `/tmp` as tmpfs
(256 MB), no Linux capabilities, `no-new-privileges` and 1 GB of memory. It has no published port and
needs outbound HTTPS to `api.anthropic.com`.

## Limits

| Variable (`.env`) | Default | Meaning |
|---|---|---|
| `CLAUDE_BRIDGE_CONCURRENCY` | 2 | Answers at the same time; more get HTTP 429 (the chat shows "busy"). |
| `CLAUDE_BRIDGE_TIMEOUT_SECONDS` | 110 | Longest answer; the process is then stopped (HTTP 504). AI Connect waits 120 s for this provider. |

`max_tokens` is not passed on: Claude Code has no such option. The model list (`GET /v1/models`)
returns the aliases `sonnet`, `opus` and `haiku`.

## Errors

| Answer | Cause |
|---|---|
| HTTP 401 "No Claude credential" | No key in AI Connect and none in the container. |
| HTTP 401 "Invalid API key" | The key or token was refused by Anthropic. |
| HTTP 429 | Already answering `CLAUDE_BRIDGE_CONCURRENCY` requests. |
| HTTP 504 | No answer within `CLAUDE_BRIDGE_TIMEOUT_SECONDS`. |
| "Could not reach http://claude-code:8095/..." | The container is not running: add `docker-compose.claude-code.yml`. |

Logs: `docker logs ce-atglance-claude-code` (model, result and time per request; no prompts, answers or keys).

## Build and test

```
docker build -t atglance/ce-atglance-claude-code:<version> claude-code
docker run --rm -v "$PWD/claude-code":/src:ro node:22-bookworm-slim sh -c 'cp -r /src /w && cd /w && node --test test/'
```

The Claude Code version is pinned in `claude-code/Dockerfile` (`CLAUDE_CODE_VERSION`). The tests run the
bridge with `test/fake-claude.mjs` in place of `claude`.
