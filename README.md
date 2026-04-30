# CAIMS — Cognee + Azure OpenAI Memory Stack

Local Docker deployment of [Cognee](https://github.com/topoteretes/cognee) with MCP transport for Claude Code, backed by Neo4j and Azure OpenAI (pinned `gpt-5.4` for extraction).

See the design doc: [`docs/superpowers/specs/2026-04-30-cognee-mcp-deployment-design.md`](docs/superpowers/specs/2026-04-30-cognee-mcp-deployment-design.md).
See the implementation plan: [`docs/superpowers/plans/2026-04-30-cognee-mcp-deployment.md`](docs/superpowers/plans/2026-04-30-cognee-mcp-deployment.md).

## Prerequisites

- Docker Desktop with WSL2 backend
- Claude Code CLI
- Azure OpenAI / Foundry resource with two deployments:
    1. A **chat-completion** deployment (e.g., `gpt-5.4`) — used for Cognee's entity/relationship extraction.
    2. A **`text-embedding-3-large`** (or compatible) deployment — chat models can't embed, this is mandatory.

## First-time setup

```bash
# 1. Copy the env template and fill in real values
cp .env.example .env
# (edit .env — set LLM_API_KEY, LLM_ENDPOINT, LLM_MODEL (deployment name),
#  EMBEDDING_API_KEY, EMBEDDING_ENDPOINT, EMBEDDING_MODEL,
#  and GRAPH_DATABASE_PASSWORD)

# 2. Bring up the stack — first run BUILDS cognee-mcp from upstream source
#    (no published image; expect 5-15 minutes for the initial build)
docker compose up -d

# 3. Verify Neo4j is healthy and the MCP endpoint responds
docker compose ps
curl -sS -N --max-time 3 http://localhost:8001/sse

# 4. Register with Claude Code (one-time, user scope = available in every project)
claude mcp add --transport sse --scope user cognee-memory http://localhost:8001/sse
claude mcp list   # cognee-memory should be 'connected'
```

## Daily ops

| Action               | Command                                                     |
|----------------------|-------------------------------------------------------------|
| Start                | `docker compose up -d`                                      |
| Stop (keep data)     | `docker compose down`                                       |
| Restart MCP only     | `docker compose restart cognee-mcp` *(does NOT pick up `.env` changes — see note below)* |
| Apply `.env` changes | `docker compose up -d --force-recreate cognee-mcp`          |
| Tail logs            | `docker compose logs -f cognee-mcp`                         |
| Open Neo4j Browser   | `http://localhost:7474` (user: `neo4j`, password from `.env`) |
| Rebuild image        | `docker compose build cognee-mcp` (pulls latest cognee main)|
| Upgrade Neo4j        | `docker compose pull neo4j && docker compose up -d`         |
| **Reset memory**     | `docker compose down -v` *(destructive — deletes all data)* |

## Backup

Volumes are prefixed by the compose project name (`caims`):

```bash
docker run --rm \
  -v caims_cognee_data:/cognee \
  -v caims_neo4j_data:/neo4j \
  -v "$PWD":/backup \
  alpine tar czf /backup/cognee-backup-$(date +%Y%m%d).tgz /cognee /neo4j
```

## Restore

```bash
# Stop the stack first
docker compose down

# Recreate empty volumes and untar into them
docker volume create caims_cognee_data
docker volume create caims_neo4j_data
docker run --rm \
  -v caims_cognee_data:/cognee \
  -v caims_neo4j_data:/neo4j \
  -v "$PWD":/backup \
  alpine tar xzf /backup/cognee-backup-YYYYMMDD.tgz -C /

docker compose up -d
```

## Troubleshooting

See the **Failure modes** table in the design doc.

Most common first-run snags:
- **`401 Unauthorized` from Azure** → `LLM_API_KEY` or `LLM_MODEL` (deployment name) wrong.
- **`DeploymentNotFound`** → `LLM_MODEL` doesn't match an actual Azure deployment name (it's the *deployment* name, not the model family).
- **`bolt: ServiceUnavailable`** → Neo4j wasn't healthy when cognee-mcp started; `docker compose restart cognee-mcp`.
- **MCP connection refused on `localhost:8001`** → check `docker compose ps` for cognee-mcp status; check logs.

## Stdio fallback (alternative to SSE)

If SSE causes issues with your Claude Code version, register a stdio variant instead. Note this requires the image to have been built at least once via `docker compose build`:

```bash
claude mcp remove cognee-memory
claude mcp add --scope user cognee-memory -- \
  docker run -i --rm --network caims_cognee_net \
  -v caims_cognee_data:/app/.cognee --env-file C:\dev\CAIMS\.env \
  caims-cognee-mcp
```

This trades fast warm queries for cleaner per-session lifecycle.

## v0.2: Memory harmony hooks (optional but recommended)

To make cognee context preload automatically at every Claude Code session start (so it feels as automatic as episodic-memory does), install the CAIMS SessionStart hook:

```bash
bash C:/dev/CAIMS/hooks/install-hooks.sh
```

This will:
- Show you the proposed change to `~/.claude/settings.json`
- Ask for `y/n` confirmation before writing
- Back up the existing settings file with a timestamped suffix

After install, every Claude Code session (in any directory) will run `preload-cognee-context.sh`, which:
- Reads the project name from `basename $PWD`
- Queries Neo4j over HTTP for top entities matching that name (max 10)
- Injects the result as a Markdown system note into Claude's context

**Cost:** $0 per session (no LLM call — pure graph query). **Latency:** <500ms typical. **Silent fail** if cognee/neo4j is down — the hook never adds error noise to your session.

To uninstall:
```bash
bash C:/dev/CAIMS/hooks/uninstall-hooks.sh
```

To test the hook standalone (any directory):
```bash
cd C:/dev/CAIMS && bash hooks/preload-cognee-context.sh   # should show CAIMS entities
cd /tmp && bash C:/dev/CAIMS/hooks/preload-cognee-context.sh ; echo $?  # should output nothing, exit 0
```

### Routing rules

The v0.2 install also requires a one-time append to your global `~/.claude/CLAUDE.md` that codifies which memory system gets which kind of fact (cognee for project knowledge, native auto-memory for user/preference data, episodic for raw conversation history). The full matrix and reasoning live in the [v0.2 design spec](docs/superpowers/specs/2026-04-30-memory-harmony-v0.2-design.md).

### Prerequisites

- `jq` on PATH — `winget install jqlang.jq` on Windows.
- v0.1 stack running — see "First-time setup" above.
