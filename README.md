# CAIMS — Cognee + Azure OpenAI Memory Stack

Persistent, project-aware memory for Claude Code, running entirely on your workstation. CAIMS turns the decisions, conventions, and gotchas that normally evaporate at the end of a session into a queryable knowledge graph — so you stop re-explaining the same context every Monday morning.

> **For AI agents installing or operating CAIMS:** see [`AGENTS.md`](AGENTS.md). This README is for humans.

## What is CAIMS?

CAIMS is a local Docker stack that combines:

- **[Cognee](https://github.com/topoteretes/cognee)** — open-source library that extracts entities and relationships from text and writes them to a knowledge graph.
- **Neo4j** — the graph database, with the Neo4j Browser GUI for inspection.
- **cognee-mcp** — a Model Context Protocol server that exposes Cognee's read/write tools to Claude Code over SSE.
- **Azure OpenAI** — does the extraction (`gpt-5.4` deployment) and embeddings (`text-embedding-3-large`).

Once registered with Claude Code, you get four practical capabilities:

1. **`cognify`** — distill a fact or decision into the graph. Example: *"CAIMS uses Azure OpenAI's gpt-5.4 deployment for extraction and text-embedding-3-large for embeddings."*
2. **`search`** — query the graph by topic. Returns synthesized answers (`search_type=GRAPH_COMPLETION`) or raw nodes and edges (`INSIGHTS`).
3. **Per-session preload** *(v0.2 hook, optional)* — injects the top entities matching the current project name into Claude's context at session start, no tool call needed.
4. **Inspection** — point a browser at `http://localhost:7474` to see exactly what's stored.

### Why you might want it

Claude Code's native auto-memory is great for *user* facts: "I prefer terse responses", "my email is X". It loads into every session, which keeps it small and fast.

It is **not** the right home for project knowledge that grows over time — architecture decisions, naming conventions, the root cause of that one nasty bug, the reason a test must hit a real database instead of a mock. Those facts should be queryable on demand, related to each other in a graph, and reachable from every project where they apply.

CAIMS is that second tier. Episodic-memory handles *"what did we say last Tuesday"*; CAIMS handles *"what did we decide."*

### What stays local

Everything except the LLM calls. The knowledge graph, embeddings, and conversation context never leave your workstation. The only outbound traffic is HTTPS to Azure OpenAI for entity extraction and embedding. Neo4j and cognee-mcp bind exclusively to `127.0.0.1`, so nothing on your LAN can reach them either.

## How it works

```
┌──────────────────── your workstation ─────────────────────────┐
│                                                               │
│  Claude Code  ── MCP / SSE ── 127.0.0.1:8001 ─┐               │
│  Browser     ── HTTP ──────── 127.0.0.1:7474 ─┤               │
│                                               │               │
│  ┌────────────────────────────────────────────┴────────┐      │
│  │ Docker Desktop                                       │      │
│  │  ┌────────────────┐         ┌──────────────────┐    │      │
│  │  │ caims-cognee-  │ ─Bolt─► │   caims-neo4j    │    │      │
│  │  │ mcp            │         │   :7474 / :7687  │    │      │
│  │  │                │         │                  │    │      │
│  │  │ Cognee + MCP   │         │                  │    │      │
│  │  │ + LanceDB      │         │                  │    │      │
│  │  │ + SQLite       │         │                  │    │      │
│  │  └────────┬───────┘         └────────┬─────────┘    │      │
│  │           │ cognee_data              │ neo4j_data   │      │
│  └───────────┴──────────────────────────┴──────────────┘      │
│                                                               │
│         outbound HTTPS                                        │
└──────────────┬────────────────────────────────────────────────┘
               ▼
       Azure OpenAI  (gpt-5.4  +  text-embedding-3-large)
```

**Write path.** Claude Code calls `cognify("CAIMS uses Azure OpenAI for extraction")`. cognee-mcp asks Azure OpenAI to pull entities (`CAIMS`, `Azure OpenAI`, `gpt-5.4`) and relationships (`uses`, `is a deployment of`) out of the text, embeds them with `text-embedding-3-large`, and writes the result to Neo4j plus the LanceDB vector store.

**Read path.** Claude Code calls `search("what does CAIMS use for embeddings?", search_type="GRAPH_COMPLETION")`. cognee-mcp embeds the query, walks the graph, and returns a synthesized answer grounded in the stored facts.

## Using it day-to-day

If you have applied the v0.2 routing rules to `~/.claude/CLAUDE.md` (see ["Routing rules"](#routing-rules) below), Claude already knows when to read and write the graph, so most of the time you will not call tools by hand. A typical session looks like:

1. **Session start.** If the v0.2 hook is installed, Claude already has the top entities for the current project preloaded.
2. **You ask a question.** Claude searches CAIMS first when the question matches "what did we decide" or "what's the convention" patterns.
3. **A decision happens.** At end-of-session, Claude proposes two or three durable facts and waits for your approval before calling `cognify`.
4. **Inspect.** Open Neo4j Browser anytime and run `MATCH (n) RETURN n LIMIT 50` to see what is actually in the graph.

### What to commit, what not to

Commit:
- Architectural decisions and their *why*.
- Project conventions (naming, structure, tooling choices).
- Non-obvious bug root causes worth remembering across sessions.
- Anything the user phrases as "from now on" or "going forward".

Do not commit:
- Raw conversation transcripts — that is episodic-memory's job.
- Information already in the codebase or git history.
- Credentials, customer PII, or NDA material.

The full routing rules between native auto-memory, CAIMS, and episodic-memory live in [`docs/superpowers/specs/2026-04-30-memory-harmony-v0.2-design.md`](docs/superpowers/specs/2026-04-30-memory-harmony-v0.2-design.md).

## Smoke test (after install)

Once setup is finished, walk through this checklist to confirm CAIMS works end-to-end:

```bash
# 1. Stack is up and Neo4j is healthy
docker compose ps                      # both services 'Up', neo4j '(healthy)'

# 2. MCP endpoint responds
curl -sS -o /dev/null -w "%{http_code}\n" http://localhost:8001/health   # expect 200

# 3. Claude Code sees the server
claude mcp list | grep cognee-memory   # expect "✓ Connected"
```

Then in a Claude Code session, ask Claude to commit a test fact and read it back:

> *"Cognify this for me: 'CAIMS smoke test on YYYY-MM-DD succeeded.' Then search the graph for 'CAIMS smoke test' to confirm it's stored."*

If the round-trip works, you're good. To clean up the test fact afterward, open Neo4j Browser and delete the matching node, or just leave it — it costs nothing.

## Design and implementation docs

- v0.1 (base stack): [`docs/superpowers/specs/2026-04-30-cognee-mcp-deployment-design.md`](docs/superpowers/specs/2026-04-30-cognee-mcp-deployment-design.md) · [implementation plan](docs/superpowers/plans/2026-04-30-cognee-mcp-deployment.md)
- v0.2 (memory harmony hooks): [`docs/superpowers/specs/2026-04-30-memory-harmony-v0.2-design.md`](docs/superpowers/specs/2026-04-30-memory-harmony-v0.2-design.md) · [implementation plan](docs/superpowers/plans/2026-04-30-memory-harmony-v0.2.md)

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
