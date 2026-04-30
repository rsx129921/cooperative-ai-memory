# AGENTS.md — CAIMS install & operation for AI agents

This file is for AI agents (Claude Code, Cursor, Copilot, etc.) installing or operating CAIMS. Humans should read [README.md](README.md). This file is structured, prose-light, and deterministic.

## What this is

CAIMS is a local Docker stack: Cognee (knowledge-graph memory) + Neo4j (graph DB) + cognee-mcp server (MCP/SSE on `127.0.0.1:8001`). It exposes long-term memory tools to Claude Code via MCP. Optional v0.2 SessionStart hook preloads cognee context per session.

## System requirements

| Requirement | Check command | Install if missing |
|---|---|---|
| Docker Desktop running | `docker version --format '{{.Server.Version}}'` | https://docs.docker.com/desktop/ |
| Claude Code CLI | `claude --version` | https://docs.claude.com/claude-code |
| `jq` (for v0.2 hooks only) | `jq --version` | `winget install jqlang.jq` (Windows) / `brew install jq` (macOS) / `apt install jq` (Linux) |
| `git` | `git --version` | standard |
| `curl` | `curl --version` | standard |
| Azure OpenAI / Foundry resource with two deployments | (manual — see "Cloud prerequisites" below) | Azure portal |

## LLM provider prerequisites

CAIMS needs an LLM provider for entity extraction and an embedding model. Several providers are supported — see [`examples/env/`](examples/env/) for ready-to-run templates. The most common starting points:

- **OpenAI** (one API key covers extraction and embeddings) — easiest.
- **Anthropic** (extraction only — embeddings still need OpenAI or similar).
- **Google Gemini** (both extraction and embeddings).
- **Ollama** (local, no API calls — slowest but private).
- **Azure OpenAI / Foundry** (two flavours; pick the template matching your endpoint URL shape).

The chat-completion model must support function calling (entity extraction relies on structured output). If the resource has private/VNet networking, add your workstation's public IP to the firewall allowlist — see [README.md#troubleshooting](README.md#troubleshooting).

## Install — v0.1 base stack

```bash
# 1. Clone the repo
git clone https://github.com/rsx129921/cooperative-ai-memory.git
cd cooperative-ai-memory
export CAIMS_HOME="$(pwd)"

# 2. Pick a provider template, copy it to .env, fill in keys
cp examples/env/openai.env .env       # or anthropic.env, gemini.env, ollama.env, azure-classic.env, azure-foundry.env
# Edit .env — required fields per template, typically:
#   LLM_API_KEY=<your-key>
#   EMBEDDING_API_KEY=<your-key or same key>
#   GRAPH_DATABASE_PASSWORD=<generate: openssl rand -base64 24 | tr -d /+= | cut -c1-24>
# See examples/env/README.md for the full provider matrix.

# 3. Clone cognee source for build context (no published image at deploy time)
git clone --depth 1 --branch main https://github.com/topoteretes/cognee.git .cognee-source

# 4. Build cognee-mcp image (5-15 min on first run)
docker compose build cognee-mcp

# 5. Bring up the stack
docker compose up -d

# 6. Wait for Neo4j healthy (typically 30-60s)
until docker compose ps neo4j --format '{{.Status}}' | grep -q '(healthy)'; do sleep 5; done

# 7. Wait for cognee-mcp HTTP server (additional 10-15s after Neo4j healthy)
until curl -sf -m 1 -o /dev/null http://localhost:8001/health; do sleep 3; done

# 8. Register MCP server with Claude Code
claude mcp add --transport sse --scope user cognee-memory http://localhost:8001/sse

# 9. Verify
claude mcp list | grep cognee-memory
# Expected: cognee-memory: http://localhost:8001/sse (SSE) - ✓ Connected
```

## Install — v0.2 SessionStart hook (optional, recommended)

```bash
# Install the hook (will prompt y/n; back up settings.json automatically)
bash $CAIMS_HOME/hooks/install-hooks.sh
# Type 'y' at the prompt.

# Verify
jq '.hooks.SessionStart' ~/.claude/settings.json
# Expected: array containing { matcher: "startup|resume|clear", hooks: [{command: "bash $CAIMS_HOME/hooks/preload-cognee-context.sh", ...}] }

# Test standalone (CAIMS dir → produces output; non-CAIMS dir → silent)
cd $CAIMS_HOME && bash hooks/preload-cognee-context.sh | head -3
cd /tmp && bash $CAIMS_HOME/hooks/preload-cognee-context.sh ; echo "exit:$?"
# Expected: 3-line markdown header + 0 (silent on /tmp)
```

## Install — v0.2 routing rules (manual, one-time)

The CLAUDE.md file at `~/.claude/CLAUDE.md` needs a "Memory routing & search strategy" section appended that teaches Claude when to use cognee vs episodic vs native auto-memory. The exact text lives in [`docs/superpowers/specs/2026-04-30-memory-harmony-v0.2-design.md`](docs/superpowers/specs/2026-04-30-memory-harmony-v0.2-design.md) under the heading "## The routing matrix (additions to global CLAUDE.md)".

To apply: read that section, paste it as an append at the end of `~/.claude/CLAUDE.md` (do not overwrite — append).

## Verification — full health sweep

```bash
# Stack
docker compose ps
# Expected: caims-neo4j (healthy) and caims-cognee-mcp (Up)

# Endpoints
curl -sS -o /dev/null -w "cognee /health -> %{http_code}\n" http://localhost:8001/health
curl -sS -o /dev/null -w "neo4j   /     -> %{http_code}\n" http://localhost:7474/
# Expected: both 200

# Claude Code
claude mcp list | grep cognee
# Expected: ✓ Connected

# Hook (if installed)
bash $CAIMS_HOME/hooks/preload-cognee-context.sh
# Expected: markdown summary with entities (when run from CAIMS dir)
```

## Daily operations

| Action | Command |
|---|---|
| Start | `docker compose up -d` |
| Stop (preserve data) | `docker compose down` |
| Stop + delete data (DESTRUCTIVE) | `docker compose down -v` |
| Restart cognee-mcp | `docker compose restart cognee-mcp` (DOES NOT reload .env) |
| Apply .env changes | `docker compose up -d --force-recreate cognee-mcp` |
| Tail logs | `docker compose logs -f cognee-mcp` |
| Pull latest cognee | `cd .cognee-source && git pull && cd .. && docker compose build cognee-mcp && docker compose up -d` |
| Backup volumes | `docker run --rm -v caims_cognee_data:/cognee -v caims_neo4j_data:/neo4j -v "$PWD":/backup alpine tar czf /backup/cognee-backup-$(date +%Y%m%d).tgz /cognee /neo4j` |

## Common failure modes

| Symptom | Diagnostic command | Likely cause + fix |
|---|---|---|
| `claude mcp list` shows cognee disconnected | `docker compose ps` | cognee-mcp not running or warming up. Wait 15s after `up -d`. |
| cognify fails with "access control" error | `docker compose logs cognee-mcp \| grep -i "access control"` | `ENABLE_BACKEND_ACCESS_CONTROL=false` missing from .env. Add it, then `docker compose up -d --force-recreate cognee-mcp`. |
| cognify fails with `401 Unauthorized` | Check .env values | Wrong API key, model name, or endpoint. Verify with curl against your provider's chat-completions endpoint using the same key. |
| cognify fails with `403 Public access disabled` or `Virtual Network` (Azure) | curl test against the endpoint | Azure resource has VNet/private endpoint enabled. Add workstation IP to firewall allowlist. |
| cognify silently produces empty graph | `docker compose logs cognee-mcp \| grep -i extract` | Chosen LLM doesn't support function calling well, OR LiteLLM config wrong. Try a stronger extraction model. For Azure: `LLM_PROVIDER` must match endpoint shape (`azure` for classic deployments, `custom` with `LLM_MODEL=openai/...` for Foundry v1 endpoints). |
| Ollama users: `connection refused` | `docker compose logs cognee-mcp \| grep -i ollama` | `LLM_ENDPOINT` is `localhost:11434` instead of `host.docker.internal:11434` (cognee-mcp runs in a container — see `examples/env/ollama.env`). |
| Hook produces no output even from CAIMS dir | `cd $CAIMS_HOME && bash hooks/preload-cognee-context.sh` standalone | Either no entities yet matching "CAIMS", or hook can't read .env, or Neo4j is down. Run `docker compose ps`, check Neo4j health, cognify a test fact. |
| `install-hooks.sh` says "no jq" | `command -v jq` | Install jq via package manager (see "System requirements" above), then re-source shell or open a new terminal. |

## File map

| Path | Purpose |
|---|---|
| `LICENSE` | Apache 2.0. |
| `README.md` | Human-facing project documentation. |
| `AGENTS.md` | This file — install & operation for AI agents. |
| `docker-compose.yml` | Stack definition (neo4j + cognee-mcp services). |
| `.env.example` | Provider-neutral env template — committed. |
| `.env` | Real secrets — gitignored. |
| `.gitignore` | Excludes `.env`, `.cognee-source/`, `*.notes.md`, etc. |
| `.cognee-source/` | Shallow git clone of upstream cognee — gitignored, used as docker build context. |
| `examples/env/` | Per-provider env templates. Pick one, copy to `.env`. |
| `hooks/preload-cognee-context.sh` | v0.2 SessionStart hook. |
| `hooks/install-hooks.sh` | Adds hook entry to `~/.claude/settings.json`. |
| `hooks/uninstall-hooks.sh` | Removes hook entry from `~/.claude/settings.json`. |
| `docs/design/` | Design specs (v0.1 deployment, v0.2 memory harmony, public release). |
| `docs/plans/` | Implementation plans. |

## What NOT to do

- **Do not commit `.env`.** It contains your provider API keys and the Neo4j password. Verify before push: `git check-ignore -v .env` should print the rule.
- **Do not bulk-import episodic-memory data into cognee.** Different tools, different roles. See routing rules.
- **Do not skip the `--force-recreate`** when applying `.env` changes — `docker compose restart` does NOT reload env files.
- **Do not run cognee-mcp without `EMBEDDING_*` env vars set.** Cognee silently falls back to public OpenAI for embeddings, which fails opaquely without an OpenAI key.
- **Do not modify `docker-compose.yml`'s `name: caims`** without also updating volume references in backup commands (`caims_cognee_data`, `caims_neo4j_data`, etc.) and the network reference in stdio-fallback (`caims_cognee_net`).

## Where to learn more

- Design rationale: [`docs/design/2026-04-30-cognee-mcp-deployment-design.md`](docs/design/2026-04-30-cognee-mcp-deployment-design.md)
- v0.2 design rationale: [`docs/design/2026-04-30-memory-harmony-v0.2-design.md`](docs/design/2026-04-30-memory-harmony-v0.2-design.md)
- Public release rationale: [`docs/design/2026-04-30-public-release-design.md`](docs/design/2026-04-30-public-release-design.md)
- Cognee upstream: https://github.com/topoteretes/cognee
- Cognee docs: https://docs.cognee.ai
- MCP spec: https://modelcontextprotocol.io
