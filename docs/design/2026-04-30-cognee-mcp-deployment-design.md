# Cognee MCP Server — Local Docker Deployment

> _Originally drafted during private development; preserved here as design reference._

**Status:** Draft for review
**Date:** 2026-04-30
**Owner:** rsx129921

## Goals

- One-command (`docker compose up -d`) deployment of Cognee with MCP transport, runnable on Windows + Docker Desktop.
- Persistent knowledge-graph memory accessible to Claude Code across sessions and projects via the MCP `cognee-memory` server.
- Use Azure OpenAI for both extraction and embeddings — no public OpenAI API, no local LLM.
- Use **Azure OpenAI Model Router** (Balanced mode, curated subset) for extraction to get cost optimization without sacrificing schema-fidelity for graph extraction.
- A real graph GUI (Neo4j Browser) for inspecting what's been ingested.
- Global Claude Code guidance (in `~/.claude/CLAUDE.md`) so Claude reliably uses the tool.

## Non-goals

- Multi-user, remote, or cloud-hosted access. All ports bound to `127.0.0.1`.
- Bulk codebase ingestion. The intended content is *distilled artifacts*: decisions, conventions, end-of-session summaries, recurring gotchas — not raw source files.
- High availability, clustering, or backup automation beyond a documented manual snapshot command.
- Authentication/authorization beyond the Neo4j password (single-user local deployment).

## Prerequisites

- **Azure OpenAI / Foundry resource in `East US 2` or `Sweden Central`** — these are the only regions that currently support Model Router deployments (per Microsoft Learn, model-router `2025-11-18`). If the existing tenant resource is elsewhere, a second resource must be provisioned in one of these regions specifically for the router.
- **Two deployments inside that resource:**
    1. A **Model Router** deployment (Balanced mode, custom subset — see [Model Router configuration](#model-router-configuration) below).
    2. A **`text-embedding-3-large`** deployment (Model Router does not route embeddings — embeddings always need their own deployment).
- Docker Desktop installed and WSL2 backend enabled on the Windows host.
- Claude Code CLI installed on the host.

## Architecture

```
┌──────────────────────────────────────────────────────────┐
│ Windows host (workstation)                               │
│                                                          │
│  Claude Code  ──── MCP/SSE ─── 127.0.0.1:8001 ─┐         │
│  Browser      ──── HTTP   ─── 127.0.0.1:7474 ─┐│         │
│  Browser      ──── HTTP   ─── 127.0.0.1:3000 ─┐││ (opt.) │
│                                               │││        │
│  ┌────────────────────────────────────────────┴┴┴─────┐ │
│  │ Docker Desktop                                      │ │
│  │                                                     │ │
│  │  ┌────────────┐    ┌────────────┐   ┌────────────┐  │ │
│  │  │ cognee-mcp │───►│   neo4j    │   │ cognee-ui  │  │ │
│  │  │            │    │ :7474/:7687│   │  (opt.)    │  │ │
│  │  │ Cognee +   │    │            │   │            │  │ │
│  │  │ MCP (SSE)  │    │            │   │            │  │ │
│  │  │ + LanceDB  │    │            │   │            │  │ │
│  │  │ + SQLite   │    │            │   │            │  │ │
│  │  └─────┬──────┘    └─────┬──────┘   └─────┬──────┘  │ │
│  │        │ cognee_data     │ neo4j_data    │          │ │
│  │        ▼                 ▼               (none)     │ │
│  │  [ Docker named volumes ]                           │ │
│  └─────────────────────────────────────────────────────┘ │
│                                                          │
│  Outbound HTTPS ─────────────────────────────────────►   │
└──────────────────────────────────────────────────────────┘
                                                  │
                                                  ▼
                                          Azure OpenAI
                              (Model Router + text-embedding-3-large)
```

## Repository layout

```
C:\dev\CAIMS\
├── docker-compose.yml
├── .env                  ← gitignored, real secrets
├── .env.example          ← committed, placeholders
├── .gitignore
├── README.md             ← quick-start (start/stop/wire to Claude Code/backup)
└── docs/
    └── superpowers/
        └── specs/
            └── 2026-04-30-cognee-mcp-deployment-design.md   ← this file
```

## Containers

| Service       | Image                                               | Bound ports (loopback only)        | Volumes                                | Purpose                                   |
|---------------|-----------------------------------------------------|------------------------------------|----------------------------------------|-------------------------------------------|
| `neo4j`       | `neo4j:5-community`                                 | `127.0.0.1:7474`, `127.0.0.1:7687` | `neo4j_data:/data`, `neo4j_logs:/logs` | Graph DB + Neo4j Browser GUI              |
| `cognee-mcp`  | `cognee/cognee-mcp:latest` *(or built locally — see Open Questions §1)* | `127.0.0.1:8001`                  | `cognee_data:/app/.cognee`             | Cognee runtime + MCP server (SSE transport) |
| `cognee-ui`   | `cognee/cognee-frontend:latest` *(verify availability — see Open Questions §2)* | `127.0.0.1:3000`                  | none                                   | Optional ingest/search web UI             |

Networking: a single user-defined bridge network (`cognee_net`). `cognee-mcp` reaches Neo4j as `bolt://neo4j:7687`. Neo4j has a healthcheck (`wget -O - http://localhost:7474 || exit 1`); `cognee-mcp` uses `depends_on: { neo4j: { condition: service_healthy } }`.

## Configuration (`.env.example`)

Exact var names will be confirmed against the upstream `cognee-mcp` release at implementation time (see Open Questions §3). Canonical mapping:

```ini
# --- LLM (Azure OpenAI Model Router for extraction) ---
LLM_PROVIDER=azure
LLM_API_KEY=
LLM_ENDPOINT=https://YOUR-RESOURCE.openai.azure.com
LLM_MODEL=model-router                 # Azure deployment name of the Model Router deployment
LLM_API_VERSION=2024-10-21             # GA API version that supports Model Router

# --- Embeddings (Azure OpenAI — Model Router does NOT route embeddings) ---
EMBEDDING_PROVIDER=azure
EMBEDDING_API_KEY=
EMBEDDING_ENDPOINT=https://YOUR-RESOURCE.openai.azure.com
EMBEDDING_MODEL=text-embedding-3-large # Azure deployment name of the embeddings deployment
EMBEDDING_API_VERSION=2024-10-21

# --- Graph DB (Neo4j) ---
GRAPH_DATABASE_PROVIDER=neo4j
GRAPH_DATABASE_URL=bolt://neo4j:7687
GRAPH_DATABASE_USERNAME=neo4j
GRAPH_DATABASE_PASSWORD=               # also passed to neo4j container as NEO4J_AUTH

# --- Vector + Relational stores (embedded defaults) ---
VECTOR_DB_PROVIDER=lancedb
DB_PROVIDER=sqlite

# --- MCP transport ---
MCP_TRANSPORT=sse
MCP_PORT=8001
```

`.env` (real values) is gitignored. `.env.example` is committed with all keys present and values blank. README documents the steps to copy and fill in.

## Model Router configuration

The Model Router deployment in Azure must be configured with a **curated model subset** so Cognee's structured extraction stays consistent. Nano-class models are excluded because their function-calling / schema-fidelity behavior is materially weaker on the entity-relationship extraction Cognee runs — including them in the pool causes occasional sparse-graph ingests that are hard to debug.

| Setting        | Value                                                |
|----------------|------------------------------------------------------|
| Deployment name | `model-router` *(used as `LLM_MODEL`)*              |
| Routing mode   | **Balanced**                                         |
| Model subset   | `gpt-5`, `gpt-5-mini`, `gpt-5.2`, `gpt-4.1`          |
| Excluded       | `gpt-5-nano`, `gpt-4.1-nano`, `gpt-4.1-mini`, `o4-mini`, all preview-class non-OpenAI models |
| Auto-update    | On (lets new GPT-5.x versions enter the pool automatically) |

**Why these specific models in the subset:**
- `gpt-5` and `gpt-5.2`: high-quality extraction for dense/complex chunks.
- `gpt-5-mini`: cost-optimized fallback that still produces clean extraction graphs.
- `gpt-4.1`: covers any router-decided edge cases where 4.1 is judged best.
- Excluding nanos and `o4-mini` prevents both schema-fidelity drift *and* the smallest-context-window trap (the effective context window of a Model Router deployment is the smallest model in the subset).

**Note on GPT-5.4:** if a frontier deployment beyond GPT-5.2 is provisioned in the tenant and *can* be added to the router subset, do so during deployment review. If it cannot (e.g., it's a preview not yet supported by the router), leave the router config above and continue using the router deployment — frontier-pinning is an explicit alternative documented in [Open Questions §6](#open-questions-resolve-during-implementation).

## Data flow

### Ingest (Claude → Cognee)

1. Claude Code calls the MCP `cognify` tool over SSE.
2. `cognee-mcp` chunks the input text.
3. For each chunk: Azure OpenAI chat completion with function calling → extracts entities and relationships.
4. For each chunk: Azure OpenAI embeddings → vector representation.
5. Nodes/edges written to Neo4j over Bolt.
6. Vectors written to LanceDB (in `cognee_data` volume).
7. Document metadata written to SQLite (in `cognee_data` volume).

### Query (Claude → Cognee)

1. Claude Code calls the MCP `search` tool with a query and a `search_type`.
2. `cognee-mcp` embeds the query (Azure OpenAI).
3. Vector lookup in LanceDB → seed nodes.
4. Graph traversal in Neo4j → expanded subgraph.
5. For `search_type=GRAPH_COMPLETION`: Azure OpenAI synthesizes a natural-language answer over the subgraph.
6. For `search_type=INSIGHTS`: raw nodes + relationships returned.
7. For `search_type=CHUNKS`: vector-similar source chunks returned.
8. Response delivered to Claude.

## Claude Code integration

After containers are up, run once on the host:

```bash
claude mcp add --transport sse --scope user cognee-memory http://localhost:8001/sse
```

`--scope user` registers the server in the user-level config so it's available across every project on the workstation, not scoped to a single repo. Verify with `claude mcp list` — should show `cognee-memory` with status `connected`.

## Global CLAUDE.md addition

The following section will be appended to `C:\Users\trace\.claude\CLAUDE.md` so Claude Code consistently uses Cognee in every session. Modeled on the existing episodic-memory section for tonal consistency.

```markdown
## Long-term project memory (cognee MCP)

You have access to a `cognee-memory` MCP server backed by a Neo4j knowledge graph and a vector store, populated incrementally across sessions. It is **distinct from episodic-memory**: episodic searches past *conversations*; cognee searches a *curated graph of facts and decisions* explicitly committed to memory.

**When to retrieve (search):**
- At the start of work on a project you've touched before — query by project name + topic.
- Before asking the user to re-explain context that may already be in memory.
- When the user references "what we decided" / "the convention we use" / "the pattern" without elaborating.
- Architectural questions where past trade-off discussions would be relevant.

**How to retrieve:**
- Call the `search` tool with `search_type=GRAPH_COMPLETION` for a synthesized answer.
- Call with `search_type=INSIGHTS` when you want the raw nodes/edges to reason over yourself.
- Always include the project name in the query so the graph can scope it.

**When to commit (cognify):**
- After the user makes an architectural or design decision that should outlive the session.
- After establishing a project convention (naming, structure, tooling choice).
- After resolving a non-obvious bug where the root cause is worth remembering.
- When the user explicitly says "remember that…" / "going forward…" / "from now on…".
- **Proactively at the end of significant work:** offer 2–3 durable takeaways from the session and ask if they should be committed. Do NOT auto-commit — surface the candidates and wait for user approval. Example: *"Based on this session, I'd like to commit these to long-term memory: (1) <project> uses X for Y because Z, (2) the convention for foo is bar, (3) when you see error E it's almost always cause C. Want me to cognify them?"*

**What NOT to commit:**
- Conversation transcripts, raw chat exchanges, or the assistant's own speculative reasoning.
- Information already trivially available in the codebase or git history.
- Anything sensitive (credentials, customer PII, NDA material). For sensitive design work, also add the episodic-memory exclusion marker to the conversation.
- **Do NOT bulk-import episodic-memory data into cognee.** Each tool plays a different role: episodic stores raw conversation archives; cognee stores curated atomic facts. If a past episodic conversation contains a durable fact you need now, search episodic for it, distill it manually, and cognify the distillation — never the transcript.

**How to commit:**
- Call the `cognify` tool with one or two concise sentences. Always lead with the project name (e.g., "CAIMS uses Azure AI Foundry's gpt-5.4 deployment for extraction and text-embedding-3-large for embeddings").
- Never call `prune` — that wipes the entire graph. Reserve `prune` for the user.

**When the server is unavailable:**
- If `/mcp` shows `cognee-memory` missing or disconnected, the Docker stack is probably stopped.
- Tell the user: "the cognee-memory server appears to be down — start it with `docker compose up -d` from `C:\dev\CAIMS`."
- Do not silently proceed without long-term memory; surface the gap.

**Relationship to episodic-memory:**
- episodic-memory → searches past *conversation history* (who said what, when, in which session).
- cognee-memory → searches a *curated graph of atomic facts and decisions* explicitly committed across sessions.
- They are **complementary, not redundant**. "What did we do?" / "What did I say last week?" → episodic. "What's our convention for X?" / "What did we decide about Y?" → cognee.
- Sensible default: search cognee first for crisp answers; fall back to episodic for raw context when cognee comes up empty. They feed different needs and should both stay populated — episodic by archive automation, cognee by deliberate distillation.
```

## Lifecycle & operations

| Action            | Command                                                                                          |
|-------------------|--------------------------------------------------------------------------------------------------|
| Start             | `docker compose up -d`                                                                           |
| Stop              | `docker compose down` *(data persists in volumes)*                                              |
| Restart MCP only  | `docker compose restart cognee-mcp`                                                              |
| Upgrade images    | `docker compose pull && docker compose up -d`                                                    |
| **Reset memory**  | `docker compose down -v` *(destructive — deletes all volumes)*                                  |
| View logs         | `docker compose logs -f cognee-mcp`                                                              |
| Manual backup     | `docker run --rm -v cognee_data:/cognee -v neo4j_data:/neo4j -v %cd%:/backup alpine tar czf /backup/cognee-backup-$(date +%Y%m%d).tgz /cognee /neo4j` |

## Verification (smoke test)

Becomes the implementation acceptance checklist.

1. `docker compose up -d` returns clean.
2. `docker compose ps` shows `neo4j` healthy and `cognee-mcp` running.
3. `http://localhost:7474` loads Neo4j Browser; log in with the configured password succeeds.
4. *(if cognee-ui is included)* `http://localhost:3000` loads the Cognee UI.
5. `claude mcp list` shows `cognee-memory` with `connected` status.
6. From Claude Code session 1: ask Claude to call `cognify` with the test sentence "CAIMS uses Azure OpenAI for extraction and embeddings."
7. Open a fresh Claude Code session in any directory; ask "What does CAIMS use for extraction?" — Claude should call `search`, retrieve from Cognee, and answer correctly.
8. In Neo4j Browser: run `MATCH (n) RETURN n LIMIT 25` — at least one node should be visible from step 6.

## Failure modes

| Symptom                                              | Likely cause                                                            | Remediation                                                                                       |
|------------------------------------------------------|-------------------------------------------------------------------------|---------------------------------------------------------------------------------------------------|
| Cognee logs `401 Unauthorized` or `404` from Azure   | Wrong API key, wrong endpoint, or wrong deployment name                 | Verify the **deployment name** matches `LLM_MODEL` / `EMBEDDING_MODEL` exactly (deployment name ≠ model family name). |
| Cognee logs `model not supported` or routing errors  | `LLM_API_VERSION` too old for Model Router                              | Use `2024-10-21` GA or newer. Confirm against the deployment's supported versions in Azure portal. |
| Cognee logs `context length exceeded` on a chunk     | Chunk routed to a smaller model in the router subset                    | Effective context window = smallest model in subset. Tighten subset (drop smaller models) OR reduce Cognee chunk size. |
| Inconsistent graph density between similar ingests   | Router selecting different underlying models per chunk                  | Either narrow the Model Subset to 2–3 closely-matched models, or pin `LLM_MODEL` to a single deployment. |
| `cognee-mcp` exits with `Connection refused` to Neo4j | Started before Neo4j was healthy                                        | Healthcheck + `depends_on` covers this; if it persists, increase `start_period` on Neo4j.        |
| Claude Code shows `cognee-memory` as disconnected    | Container down, or Claude Code version pre-dates SSE transport support  | `docker compose ps` to verify; if version-related, fall back to stdio variant (Open Questions §4). |
| `cognify` runs but Neo4j stays empty                 | Router selected a model that fumbled function calling                   | Tighten Model Subset to OpenAI gpt-5/5.2/5-mini/4.1 only (no preview-class non-OpenAI models).   |
| Neo4j Browser refuses login                          | `NEO4J_AUTH` env mismatch with what was set on first volume init        | If first run, `docker compose down -v` and recreate (destroys data); else use `cypher-shell`.    |
| Model Router deployment not appearing in Azure       | Resource not in supported region                                        | Model Router deployments are limited to `East US 2` and `Sweden Central`. Provision a resource there. |

## Security posture

- All ports bound to `127.0.0.1` — no LAN exposure.
- Neo4j password set via `.env` (gitignored), minimum 12 chars, generated.
- Azure keys live only in `.env` and inside the running container's environment; never logged, never committed.
- Cognee data volumes are local to Docker Desktop's VM; treat as workstation-confidential.
- No outbound traffic except to Azure OpenAI (and image registries during pulls).

## Open questions (resolve during implementation)

1. **Image availability — `cognee/cognee-mcp:latest`.** Confirm the image is published on Docker Hub. If not, the compose file uses `build:` pointing at the upstream `cognee-mcp` Git repo and the README documents the build step.
2. **Cognee UI image.** Confirm `cognee/cognee-frontend` (or equivalent) exists. If unavailable, drop the `cognee-ui` service from compose; the Neo4j Browser is the primary GUI either way.
3. **Exact env var names.** The Cognee project has shifted env var conventions across versions (e.g., `LLM_PROVIDER` vs `LLM_API_PROVIDER`, `EMBEDDING_*` vs `EMBEDDING_API_*`). Pin to the names in the `cognee-mcp` README at the version we deploy and update `.env.example` accordingly.
4. **SSE vs stdio fallback.** Confirm Claude Code on Windows handles `--transport sse` cleanly. If issues surface, document a stdio-based alternative (`claude mcp add cognee-memory -- docker run -i --rm --network cognee_net -v cognee_data:/app/.cognee --env-file .env cognee/cognee-mcp:latest`) as a fallback in the README.
5. **Neo4j heap sizing.** Default Neo4j 5 community heap is small. For typical memory workloads it's fine; if the graph grows, set `NEO4J_dbms_memory_heap_max__size` in compose. Defer until needed.
6. **Frontier model availability for the router subset.** During deployment, confirm which GPT-5.x versions are addable to the Model Router subset (the Microsoft Learn doc lists `gpt-5`, `gpt-5-mini`, `gpt-5-nano`, `gpt-5-chat`, `gpt-5.2`, `gpt-5.2-chat` as of router version `2025-11-18`). If a newer frontier (e.g., GPT-5.4) is available *and* routable, add it to the subset. If it's not yet routable, document it in the README as an alternative `LLM_MODEL=<frontier-deployment-name>` swap for users who prefer pinning over routing.
7. **API version compatibility.** `LLM_API_VERSION=2024-10-21` is GA and supports Model Router as of writing; verify no router-specific features in use (e.g., subset configuration via API) require a newer preview version. Bump if needed.
