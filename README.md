# CAIMS — Cooperative AI Memory System

Persistent, project-aware memory for Claude Code, running entirely on your workstation. CAIMS turns the decisions, conventions, and gotchas that normally evaporate at the end of a session into a queryable knowledge graph — so you stop re-explaining the same context every Monday morning.

> **For AI agents installing or operating CAIMS:** see [`AGENTS.md`](AGENTS.md). This README is for humans.

## What is CAIMS?

CAIMS is a local Docker stack that combines:

- **[Cognee](https://github.com/topoteretes/cognee)** — open-source library that extracts entities and relationships from text and writes them to a knowledge graph.
- **Neo4j** — the graph database, with the Neo4j Browser GUI for inspection.
- **cognee-mcp** — a Model Context Protocol server that exposes Cognee's read/write tools to Claude Code over SSE.
- **An LLM provider** (OpenAI, Anthropic, Gemini, Ollama, Azure, or any OpenAI-compatible endpoint) — does the entity extraction and embeddings. See [`examples/env/`](examples/env/) for ready-to-run templates.

Once registered with Claude Code, you get four practical capabilities:

1. **`cognify`** — distill a fact or decision into the graph. Example: *"CAIMS uses Cognee for extraction and writes a knowledge graph to Neo4j."*
2. **`search`** — query the graph by topic. Returns synthesized answers (`search_type=GRAPH_COMPLETION`) or raw nodes and edges (`INSIGHTS`).
3. **Per-session preload** *(v0.2 hook, optional)* — injects the top entities matching the current project name into Claude's context at session start, no tool call needed.
4. **Inspection** — point a browser at `http://localhost:7474` to see exactly what's stored.

### Why you might want it

Claude Code's native auto-memory is great for *user* facts: "I prefer terse responses", "my email is X". It loads into every session, which keeps it small and fast.

It is **not** the right home for project knowledge that grows over time — architecture decisions, naming conventions, the root cause of that one nasty bug, the reason a test must hit a real database instead of a mock. Those facts should be queryable on demand, related to each other in a graph, and reachable from every project where they apply.

CAIMS is that second tier — and it's designed to **cooperate** with two other memory systems Claude already has. The next section breaks down which fact belongs where.

### What stays local

Everything except the LLM calls. The knowledge graph, embeddings, and conversation context never leave your workstation. The only outbound traffic is HTTPS to your chosen LLM provider for entity extraction and embedding (zero outbound traffic if you pick the Ollama template). Neo4j and cognee-mcp bind exclusively to `127.0.0.1`, so nothing on your LAN can reach them either.

## How the three memory systems cooperate

The **"Cooperative"** in CAIMS refers to three memory systems working together — *not* to multi-user collaboration. CAIMS is one of them; it only earns its keep when paired with the other two.

| System | What it stores | How it loads | Where it lives |
|---|---|---|---|
| **Native auto-memory** | User identity, durable preferences, feedback, project status — small, stable facts | Loaded into every session automatically | `~/.claude/projects/<repo>/memory/` (built into Claude Code) |
| **CAIMS** (this repo) | Architecture, conventions, design decisions, non-obvious bug root causes — facts that benefit from a graph | Queried on demand via the `cognee-memory` MCP server | Local Docker stack (Cognee + Neo4j + your chosen LLM provider) |
| **Episodic-memory** | Raw conversation transcripts — *who said what, when* | Searched on demand via the `episodic-memory` MCP server | Local SQLite + embeddings, indexed from `~/.claude/projects/` |

The **routing matrix** in `~/.claude/CLAUDE.md` (installed as part of v0.2 setup — see [the v0.2 design spec](docs/superpowers/specs/2026-04-30-memory-harmony-v0.2-design.md)) tells Claude which system to use for which kind of fact. The short version:

- *"From now on, prefer X over Y"* → **native auto-memory**
- *"We decided X because Y"* / *"the convention is Z"* → **CAIMS**
- *"What did we say last Tuesday?"* / *"how did we approach that bug back in March?"* → **episodic-memory**

Volume scales differently by design: native stays tiny so it can be loaded every session, CAIMS grows freely because it's queried only when needed, episodic accumulates passively as you work.

### Installing the other two

**Native auto-memory** is built into Claude Code — nothing to install. It writes to `~/.claude/projects/<repo>/memory/` automatically whenever Claude saves a user, feedback, project, or reference memory.

**Episodic-memory** is a separate Claude Code plugin maintained by [Jesse Vincent](https://github.com/obra/episodic-memory). Install it once and it auto-indexes every session you finish from that point on:

```bash
# In any Claude Code session:
/plugin install episodic-memory@superpowers-marketplace
```

After installation it exposes MCP tools (`episodic_memory_search`, `episodic_memory_show`) that the routing rules reference. Repo: <https://github.com/obra/episodic-memory>.

> **Recommended install order:** native is automatic, so install **CAIMS first** (the rest of this README), then **episodic-memory**, then apply the v0.2 routing rules to `~/.claude/CLAUDE.md`. Doing it in that order means the routing rules don't reference tools that aren't yet registered.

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
       LLM provider  (extraction + embeddings)
       e.g. OpenAI, Anthropic, Gemini, Ollama, Azure
```

**Write path.** Claude Code calls `cognify("CAIMS uses Cognee for extraction")`. cognee-mcp asks your configured LLM provider to pull entities (`CAIMS`, `Cognee`, `Neo4j`) and relationships (`uses`, `writes to`) out of the text, embeds them with the embedding model, and writes the result to Neo4j plus the LanceDB vector store.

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

- Docker Desktop (WSL2 backend on Windows)
- Claude Code CLI
- An LLM provider that supports both **chat completion** (for entity extraction) and **embeddings**. Easiest start is OpenAI (one API key covers both). See [`examples/env/`](examples/env/) for the full list of supported providers and ready-to-run templates.

## First-time setup

```bash
# 0. Set CAIMS_HOME so subsequent commands work as written
export CAIMS_HOME="$(pwd)"

# 1. Pick a provider template, copy it to .env, fill in keys
cp examples/env/openai.env .env       # or anthropic.env, gemini.env, ollama.env, azure-classic.env, azure-foundry.env
# Edit .env — fill in API key(s) and a Neo4j password
# Generate a Neo4j password: openssl rand -base64 24 | tr -d /+= | cut -c1-24
$EDITOR .env

# 2. Clone Cognee upstream as the docker build context (no published image yet)
git clone --depth 1 --branch main https://github.com/topoteretes/cognee.git .cognee-source

# 3. Bring up the stack — first run BUILDS cognee-mcp from upstream source
#    (expect 5-15 minutes for the initial build)
docker compose up -d

# 4. Verify Neo4j is healthy and the MCP endpoint responds
docker compose ps
curl -sS -N --max-time 3 http://localhost:8001/sse

# 5. Register with Claude Code (one-time, user scope = available in every project)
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
- **`401 Unauthorized` from your LLM provider** → `LLM_API_KEY` is wrong, expired, or `LLM_MODEL` doesn't match a model the key has access to.
- **`DeploymentNotFound` (Azure)** → `LLM_MODEL` doesn't match an actual Azure deployment name (it's the *deployment* name, not the model family).
- **`bolt: ServiceUnavailable`** → Neo4j wasn't healthy when cognee-mcp started; `docker compose restart cognee-mcp`.
- **MCP connection refused on `localhost:8001`** → check `docker compose ps` for cognee-mcp status; check logs.
- **Empty graph after cognify (no entities extracted)** → the chosen `LLM_MODEL` may not support function calling well. Try a stronger extraction model (e.g. `gpt-4o-mini` instead of `gpt-3.5-turbo`).
- **Ollama users: connection refused** → `LLM_ENDPOINT` must point at `host.docker.internal:11434`, not `localhost:11434` (cognee-mcp runs in a container).

## Stdio fallback (alternative to SSE)

If SSE causes issues with your Claude Code version, register a stdio variant instead. Note this requires the image to have been built at least once via `docker compose build`:

```bash
claude mcp remove cognee-memory
claude mcp add --scope user cognee-memory -- \
  docker run -i --rm --network caims_cognee_net \
  -v caims_cognee_data:/app/.cognee --env-file $CAIMS_HOME/.env \
  caims-cognee-mcp
```

This trades fast warm queries for cleaner per-session lifecycle.

## v0.2: Memory harmony hooks (optional but recommended)

To make cognee context preload automatically at every Claude Code session start (so it feels as automatic as episodic-memory does), install the CAIMS SessionStart hook:

```bash
bash $CAIMS_HOME/hooks/install-hooks.sh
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
bash $CAIMS_HOME/hooks/uninstall-hooks.sh
```

To test the hook standalone (any directory):
```bash
cd $CAIMS_HOME && bash hooks/preload-cognee-context.sh   # should show CAIMS entities
cd /tmp && bash $CAIMS_HOME/hooks/preload-cognee-context.sh ; echo $?  # should output nothing, exit 0
```

### Routing rules

The v0.2 install also requires a one-time append to your global `~/.claude/CLAUDE.md` that codifies which memory system gets which kind of fact (cognee for project knowledge, native auto-memory for user/preference data, episodic for raw conversation history). The full matrix and reasoning live in the [v0.2 design spec](docs/superpowers/specs/2026-04-30-memory-harmony-v0.2-design.md).

### Prerequisites

- `jq` on PATH — `winget install jqlang.jq` on Windows.
- v0.1 stack running — see "First-time setup" above.
