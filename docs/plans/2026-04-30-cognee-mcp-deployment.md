# Cognee MCP Docker Deployment — Implementation Plan

> _Originally drafted during private development; preserved here as design reference._

> **For agentic workers:** REQUIRED SUB-SKILL: Use `superpowers:subagent-driven-development` (recommended) or `superpowers:executing-plans` to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Stand up a local Docker deployment of Cognee with MCP transport so Claude Code has persistent knowledge-graph memory across sessions, backed by Neo4j and Azure OpenAI Model Router.

**Architecture:** Three Docker containers on a user-defined bridge network — `neo4j` (graph DB + Browser GUI), `cognee-mcp` (Cognee runtime + MCP/SSE server), and an optional `cognee-ui` sidecar. All ports bound to `127.0.0.1`. LLM extraction calls go to Azure OpenAI Model Router (Balanced mode, curated subset); embeddings to a separate `text-embedding-3-large` deployment. Claude Code connects via `claude mcp add --transport sse`.

**Tech Stack:** Docker Compose, Neo4j 5 Community, `cognee/cognee-mcp` (Python, embedded LanceDB + SQLite), Azure OpenAI (Model Router + text-embedding-3-large), Claude Code CLI MCP integration.

**Spec:** `docs/design/2026-04-30-cognee-mcp-deployment-design.md`

---

## File Structure

| Path                                    | Action  | Responsibility                                                                |
|-----------------------------------------|---------|-------------------------------------------------------------------------------|
| `C:\dev\CAIMS\docker-compose.yml`       | Create  | Sole orchestration file. Defines all services, network, volumes, healthchecks.|
| `C:\dev\CAIMS\.env.example`             | Create  | Committed template with every env var present and values blank.               |
| `C:\dev\CAIMS\.env`                     | Create  | Real secrets (gitignored). Filled in from Task 1 captures.                    |
| `C:\dev\CAIMS\README.md`                | Create  | Quickstart: prereqs, start, stop, wire to Claude Code, backup, reset.         |
| `C:\dev\CAIMS\.gitignore`               | Modify  | Already excludes `.env*` (verify).                                            |
| `C:\Users\trace\.claude\CLAUDE.md`      | Modify  | Append the cognee-memory section from spec §"Global CLAUDE.md addition".     |

No source code files — this is an infrastructure deployment.

---

## Task 1: Provision Azure resources and capture deployment metadata

**Files:** None modified in this task. Output is a scratch file the engineer keeps locally with Azure values to paste into `.env` later.

**Why first:** Every later task that touches `cognee-mcp` config needs the Azure endpoint, API key, and deployment names. Provisioning is manual click-ops in the Azure portal and may take a few minutes for deployment readiness. Resolving it first prevents stalls later.

- [ ] **Step 1.1: Verify or create Azure OpenAI / Foundry resource in a Model-Router-supported region**

In the Azure portal (`portal.azure.com`):
1. Navigate to **Foundry** (or Azure OpenAI) → **Resources**.
2. Confirm a resource exists in **`East US 2`** or **`Sweden Central`**. If not, create one with these properties:
   - Subscription: (user's choice)
   - Resource group: `caims-rg` (or existing)
   - Region: `East US 2` (preferred) or `Sweden Central`
   - Pricing tier: Standard S0
   - Name: e.g. `caims-aoai-eus2`

Document the resource name in the scratch file.

- [ ] **Step 1.2: Create the Model Router deployment**

In the Foundry resource → **Deployments** → **+ Deploy model**:
1. Select **Model router** from the catalog.
2. Choose **Custom deploy**.
3. Set:
   - Deployment name: `model-router`
   - Routing mode: **Balanced**
   - Model subset: **`gpt-5`**, **`gpt-5-mini`**, **`gpt-5.2`**, **`gpt-4.1`** (toggle off all nano variants and `o4-mini`; toggle off all preview-class non-OpenAI models)
   - Auto-update: **On**
   - Deployment type: **Global Standard** or **Data Zone Standard**
4. Confirm. Wait until status is `Succeeded`.

Document the exact deployment name in the scratch file.

- [ ] **Step 1.3: Create the text-embedding-3-large deployment**

Same resource → **Deployments** → **+ Deploy model**:
1. Select **`text-embedding-3-large`**.
2. Deployment name: `text-embedding-3-large` (keep simple — matches the `EMBEDDING_MODEL` placeholder in `.env.example`).
3. Deployment type: matches Model Router deployment type for consistency.
4. Confirm. Wait until status is `Succeeded`.

Document the deployment name.

- [ ] **Step 1.4: Capture endpoint URL, API key, and API version**

In the Foundry resource → **Keys and Endpoint**:
1. Copy the **Endpoint** URL (looks like `https://caims-aoai-eus2.openai.azure.com/`).
2. Copy **KEY 1** (treat as a secret — do not commit, do not paste into chat).
3. In **Deployments** → click `model-router` → confirm a supported API version. `2024-10-21` GA is the default target; if the portal shows a newer GA, use that.

Save to the scratch file (NOT in the repo) with this shape:
```
AZURE_OPENAI_ENDPOINT=https://caims-aoai-eus2.openai.azure.com
AZURE_OPENAI_API_KEY=<paste here>
AZURE_OPENAI_API_VERSION=2024-10-21
LLM_DEPLOYMENT_NAME=model-router
EMBEDDING_DEPLOYMENT_NAME=text-embedding-3-large
```

- [ ] **Step 1.5: Smoke-test the Model Router deployment with curl**

Verify the deployment responds before moving on. Run from the Windows host:

```bash
curl -sS -X POST \
  "https://caims-aoai-eus2.openai.azure.com/openai/deployments/model-router/chat/completions?api-version=2024-10-21" \
  -H "api-key: <paste-key-here>" \
  -H "Content-Type: application/json" \
  -d '{"messages":[{"role":"user","content":"reply with the word OK only"}],"max_tokens":10}'
```

Expected: HTTP 200 with a JSON body containing `"content":"OK"` (or similar). Any 401/404 means a config mismatch — fix before proceeding.

- [ ] **Step 1.6: Smoke-test the embedding deployment with curl**

```bash
curl -sS -X POST \
  "https://caims-aoai-eus2.openai.azure.com/openai/deployments/text-embedding-3-large/embeddings?api-version=2024-10-21" \
  -H "api-key: <paste-key-here>" \
  -H "Content-Type: application/json" \
  -d '{"input":"hello world"}'
```

Expected: HTTP 200, JSON body containing a `data[0].embedding` array of 3072 floats.

**No commit in this task** — nothing changed in the repo yet.

---

## Task 2: Verify upstream `cognee-mcp` image and pin env-var conventions

**Files:** Creates `docs/plans/2026-04-30-cognee-mcp-deployment.notes.md` (scratch notes; gitignored).

**Why:** Spec Open Questions §1, §2, §3 — the `cognee-mcp` Docker image existence, the `cognee-frontend` image existence, and the exact env-var names all need pinning before the compose file is written.

- [ ] **Step 2.1: Confirm `cognee/cognee-mcp` image exists on Docker Hub**

Run from the Windows host:

```bash
docker manifest inspect cognee/cognee-mcp:latest 2>&1 | head -5
```

Expected outcomes (record which one in scratch notes):
- **Outcome A (preferred):** Returns a JSON manifest. Image is published — Task 4 will use `image: cognee/cognee-mcp:latest`.
- **Outcome B:** Returns `no such manifest` or similar. Image is NOT published — Task 4 will instead build locally from upstream (`build: { context: https://github.com/topoteretes/cognee.git#main:cognee-mcp }` or equivalent).

- [ ] **Step 2.2: Read the current `cognee-mcp` README for env-var conventions**

Open in browser: `https://github.com/topoteretes/cognee/tree/main/cognee-mcp`. Locate the README and the `.env.template` (or equivalent).

Record in scratch notes the EXACT variable names for:
- LLM provider (`LLM_PROVIDER` vs `LLM_API_PROVIDER` — varies by version)
- LLM API key, endpoint, model, API version
- Embedding provider, key, endpoint, model, API version
- Graph DB provider + connection
- Vector DB provider
- Relational DB provider
- MCP transport selector and port

These confirm or correct the placeholder names in the spec's `.env.example`. If any name differs from the spec, prefer the upstream name (the spec was a snapshot; upstream is canonical at deploy time).

- [ ] **Step 2.3: Confirm the MCP server's internal port and transport flag**

In the same `cognee-mcp` README, find:
- Default container port for SSE mode (commonly `8000`).
- The flag or env var that selects SSE transport (commonly `--transport sse` arg or `MCP_TRANSPORT=sse` env).

Record in scratch notes — Task 4's compose port mapping uses these.

- [ ] **Step 2.4: Confirm `cognee/cognee-frontend` image existence**

```bash
docker manifest inspect cognee/cognee-frontend:latest 2>&1 | head -5
```

Record outcome:
- **Outcome A:** Image exists — `cognee-ui` service stays in compose (Task 10).
- **Outcome B:** Image not found — drop the `cognee-ui` service entirely. Neo4j Browser remains the GUI.

- [ ] **Step 2.5: Stage the scratch notes file (gitignored)**

```bash
echo "*.notes.md" >> C:/dev/CAIMS/.gitignore
```

Then write findings to `C:/dev/CAIMS/docs/plans/2026-04-30-cognee-mcp-deployment.notes.md` with sections for each step's outcome.

- [ ] **Step 2.6: Commit the .gitignore update**

```bash
cd C:/dev/CAIMS && git add .gitignore && git commit -m "chore: ignore .notes.md scratch files"
```

---

## Task 3: Generate Neo4j password and write env files

**Files:**
- Create: `C:\dev\CAIMS\.env.example`
- Create: `C:\dev\CAIMS\.env`
- Verify: `C:\dev\CAIMS\.gitignore` already excludes `.env`

- [ ] **Step 3.1: Verify `.gitignore` excludes `.env`**

```bash
grep -n "^\.env$" C:/dev/CAIMS/.gitignore
```

Expected: line matching `.env`. If absent, add it before continuing:

```bash
echo ".env" >> C:/dev/CAIMS/.gitignore
```

- [ ] **Step 3.2: Generate a Neo4j password (24 chars, base64-safe)**

```bash
openssl rand -base64 24 | tr -d '/+=' | cut -c1-24
```

Or in PowerShell if openssl isn't available:
```powershell
-join ((48..57) + (65..90) + (97..122) | Get-Random -Count 24 | ForEach-Object { [char]$_ })
```

Copy the result — it goes into `.env` in step 3.4.

- [ ] **Step 3.3: Write `.env.example` (committed template)**

Use the EXACT variable names confirmed in Task 2.2. If they match the spec, the file content is:

```ini
# Azure OpenAI — Model Router for extraction
LLM_PROVIDER=azure
LLM_API_KEY=
LLM_ENDPOINT=
LLM_MODEL=model-router
LLM_API_VERSION=2024-10-21

# Azure OpenAI — embeddings (separate deployment; Model Router does not route embeddings)
EMBEDDING_PROVIDER=azure
EMBEDDING_API_KEY=
EMBEDDING_ENDPOINT=
EMBEDDING_MODEL=text-embedding-3-large
EMBEDDING_API_VERSION=2024-10-21

# Graph DB (Neo4j)
GRAPH_DATABASE_PROVIDER=neo4j
GRAPH_DATABASE_URL=bolt://neo4j:7687
GRAPH_DATABASE_USERNAME=neo4j
GRAPH_DATABASE_PASSWORD=

# Vector + Relational stores (embedded defaults)
VECTOR_DB_PROVIDER=lancedb
DB_PROVIDER=sqlite

# MCP transport
MCP_TRANSPORT=sse
MCP_PORT=8000
```

Note: `MCP_PORT` is the **container-internal** port. The host-side port (`8001`) is set in `docker-compose.yml`'s port mapping.

If Task 2.2 found different upstream var names, substitute them here BEFORE writing the file.

Write with:
```bash
# (use the Write tool to create C:/dev/CAIMS/.env.example with the content above)
```

- [ ] **Step 3.4: Write `.env` (real values, gitignored)**

Copy `.env.example` to `.env` and fill in:
- `LLM_API_KEY` and `EMBEDDING_API_KEY` ← Azure key from Task 1.4
- `LLM_ENDPOINT` and `EMBEDDING_ENDPOINT` ← Azure endpoint from Task 1.4 (with trailing slash stripped)
- `GRAPH_DATABASE_PASSWORD` ← password from Step 3.2

- [ ] **Step 3.5: Verify `.env` is NOT staged**

```bash
cd C:/dev/CAIMS && git status
```

Expected: `.env.example` listed under untracked files. `.env` MUST NOT appear (because of `.gitignore`). If `.env` appears, stop and fix `.gitignore` immediately.

- [ ] **Step 3.6: Commit `.env.example`**

```bash
cd C:/dev/CAIMS && git add .env.example && git commit -m "chore: add .env.example template"
```

---

## Task 4: Write `docker-compose.yml`

**Files:** Create `C:\dev\CAIMS\docker-compose.yml`.

- [ ] **Step 4.1: Write the compose file**

Use the Write tool to create `C:/dev/CAIMS/docker-compose.yml` with this content:

```yaml
name: caims

networks:
  cognee_net:
    driver: bridge

volumes:
  neo4j_data:
  neo4j_logs:
  cognee_data:

services:
  neo4j:
    image: neo4j:5-community
    container_name: caims-neo4j
    restart: unless-stopped
    networks: [cognee_net]
    ports:
      - "127.0.0.1:7474:7474"   # Browser
      - "127.0.0.1:7687:7687"   # Bolt
    environment:
      NEO4J_AUTH: "neo4j/${GRAPH_DATABASE_PASSWORD}"
      NEO4J_PLUGINS: '["apoc"]'
    volumes:
      - neo4j_data:/data
      - neo4j_logs:/logs
    healthcheck:
      test: ["CMD-SHELL", "wget --no-verbose --tries=1 --spider http://localhost:7474 || exit 1"]
      interval: 10s
      timeout: 5s
      retries: 12
      start_period: 30s

  cognee-mcp:
    image: cognee/cognee-mcp:latest
    container_name: caims-cognee-mcp
    restart: unless-stopped
    networks: [cognee_net]
    ports:
      - "127.0.0.1:8001:8000"   # host 8001 → container 8000 (SSE default)
    env_file: .env
    volumes:
      - cognee_data:/app/.cognee
    depends_on:
      neo4j:
        condition: service_healthy
```

**If Task 2.1 returned Outcome B** (image not published), replace the `image:` line on `cognee-mcp` with:

```yaml
    build:
      context: https://github.com/topoteretes/cognee.git#main
      dockerfile: cognee-mcp/Dockerfile
```

**If Task 2.3 found a different default container port** (not 8000), update the right side of the `cognee-mcp` port mapping accordingly.

- [ ] **Step 4.2: Validate compose syntax**

```bash
cd C:/dev/CAIMS && docker compose config > /dev/null
```

Expected: no output, exit code 0. Any error → fix the YAML before continuing.

- [ ] **Step 4.3: Commit**

```bash
cd C:/dev/CAIMS && git add docker-compose.yml && git commit -m "feat: add docker-compose for neo4j + cognee-mcp"
```

---

## Task 5: Bring up Neo4j and verify it's healthy

**Files:** None modified.

- [ ] **Step 5.1: Pull the Neo4j image**

```bash
cd C:/dev/CAIMS && docker compose pull neo4j
```

Expected: image downloaded, no errors.

- [ ] **Step 5.2: Start Neo4j**

```bash
cd C:/dev/CAIMS && docker compose up -d neo4j
```

Expected: `Container caims-neo4j  Started`.

- [ ] **Step 5.3: Wait for Neo4j to become healthy**

```bash
cd C:/dev/CAIMS && docker compose ps neo4j
```

Re-run every 10s until the `STATUS` column shows `Up X seconds (healthy)`. Should take 30–90 seconds on first run.

If `unhealthy` after 3 minutes, check logs:
```bash
docker compose logs neo4j | tail -50
```

Common issue: `NEO4J_AUTH` mismatch — the volume was initialized with a different password on a prior attempt. Fix by `docker compose down -v` then re-running this task (destroys volume data, but it's empty here).

- [ ] **Step 5.4: Open Neo4j Browser and log in**

In a browser on the host, open `http://localhost:7474`.

Expected: Neo4j Browser loads. Connect URL = `bolt://localhost:7687`. Username = `neo4j`. Password = the value of `GRAPH_DATABASE_PASSWORD` from `.env`. Login should succeed.

- [ ] **Step 5.5: Run a baseline Cypher query**

In Neo4j Browser, paste and run:

```cypher
MATCH (n) RETURN count(n) AS nodeCount;
```

Expected: a result table with `nodeCount = 0`. Confirms the DB is empty and reachable.

**No commit in this task** — verification only.

---

## Task 6: Bring up `cognee-mcp` and verify SSE endpoint

**Files:** None modified.

- [ ] **Step 6.1: Pull the cognee-mcp image (if Task 2.1 returned Outcome A)**

```bash
cd C:/dev/CAIMS && docker compose pull cognee-mcp
```

If Task 2.1 returned Outcome B (build mode), instead:
```bash
cd C:/dev/CAIMS && docker compose build cognee-mcp
```

This may take 3–10 minutes for first build.

- [ ] **Step 6.2: Start cognee-mcp**

```bash
cd C:/dev/CAIMS && docker compose up -d cognee-mcp
```

Expected: `Container caims-cognee-mcp  Started`.

- [ ] **Step 6.3: Tail logs and confirm clean startup**

```bash
cd C:/dev/CAIMS && docker compose logs -f cognee-mcp
```

Expected (within 30 seconds):
- A line indicating MCP server is listening (e.g. `Uvicorn running on http://0.0.0.0:8000`).
- No traceback, no `401`, no `connection refused` for `bolt://neo4j:7687`.

Common failures and fixes:
| Log line                                             | Cause                                  | Fix                                          |
|------------------------------------------------------|----------------------------------------|----------------------------------------------|
| `azure.core.exceptions.ClientAuthenticationError`    | Bad `LLM_API_KEY`                      | Re-paste key into `.env`, `docker compose restart cognee-mcp`. |
| `DeploymentNotFound`                                 | `LLM_MODEL` ≠ Azure deployment name    | Fix `.env`, restart.                          |
| `neo4j.exceptions.ServiceUnavailable`                | Started before Neo4j ready             | `docker compose restart cognee-mcp`.          |
| `Unrecognized arguments` / unknown env var           | Task 2.2 found different var names     | Update `.env` and `.env.example` to match.    |

Press `Ctrl-C` to exit log tail (container keeps running).

- [ ] **Step 6.4: Verify the SSE endpoint responds**

```bash
curl -sS -N --max-time 3 http://localhost:8001/sse
```

Expected: connection opens (no error), and the command times out after 3 seconds (because SSE is a long-lived stream). A `Connection refused` or `404` means the port mapping or transport mode is wrong — recheck Task 4.1 port mapping and `.env` `MCP_TRANSPORT=sse`.

**No commit in this task** — verification only.

---

## Task 7: Register the MCP server in Claude Code

**Files:** None modified in this repo. Claude Code writes to its own user-scope config file.

- [ ] **Step 7.1: Add the MCP server**

```bash
claude mcp add --transport sse --scope user cognee-memory http://localhost:8001/sse
```

Expected: `Added MCP server cognee-memory` (exact wording varies by Claude Code version).

- [ ] **Step 7.2: Verify registration**

```bash
claude mcp list
```

Expected: a row for `cognee-memory` with status `connected`. If status is `failed` or `disconnected`, re-check Task 6.4.

- [ ] **Step 7.3: Verify tools are exposed in a Claude Code session**

In a fresh terminal, start a new Claude Code session in any directory:
```bash
cd /tmp && claude
```

In the session, type `/mcp` and press enter. Expected: a panel listing `cognee-memory` and the tools it exposes (likely `cognify`, `search`, `prune`, possibly more). Quit the session with `/exit`.

If `/mcp` shows the server but with zero tools, `cognee-mcp` started but isn't registering tools — check `docker compose logs cognee-mcp` for errors.

**No commit in this task.**

---

## Task 8: Smoke-test ingest and retrieval

**Files:** None modified.

- [ ] **Step 8.1: Ingest a test fact via Claude Code**

In a new Claude Code session in any directory:
```bash
cd /tmp && claude
```

Send this message to Claude:
> Use the cognee `cognify` tool to remember: "CAIMS is a local Docker deployment of Cognee that uses Azure OpenAI Model Router for extraction and text-embedding-3-large for embeddings, with Neo4j as the graph backend."

Expected: Claude calls the `cognify` tool. The MCP transport carries the call; `cognee-mcp` extracts entities/relationships via Azure, writes to Neo4j + LanceDB. The tool returns success.

If Claude responds without calling the tool, prompt more directly: "Call the cognify MCP tool with the following text: ..."

- [ ] **Step 8.2: Verify nodes appeared in Neo4j**

In Neo4j Browser at `http://localhost:7474`, run:

```cypher
MATCH (n) RETURN n LIMIT 50;
```

Expected: a graph visualization showing nodes (likely entities like "CAIMS", "Cognee", "Azure OpenAI Model Router", "Neo4j", "text-embedding-3-large") connected by relationships. Click any node to inspect its properties.

If the graph is empty, check `docker compose logs cognee-mcp` for extraction errors. Most common: function-calling failure on the routed model — re-tighten Model Subset (Task 1.2) to OpenAI-only models.

- [ ] **Step 8.3: Quit and re-launch Claude Code in a different directory**

```bash
# In the existing session: /exit
cd C:/Users/trace && claude
```

This proves cross-session persistence — new session, different working directory, fresh context.

- [ ] **Step 8.4: Query via Claude Code**

Send this message:
> Use the cognee `search` tool with `search_type=GRAPH_COMPLETION` to answer: "What does CAIMS use for extraction?"

Expected: Claude calls `search`, receives a synthesized answer mentioning "Azure OpenAI Model Router," and relays it to you.

If Claude refuses to use the tool, prompt: "Call the cognee search MCP tool directly with that query."

- [ ] **Step 8.5: Quit**

`/exit` from the Claude Code session. Smoke test complete.

**No commit in this task.**

---

## Task 9: Update global `CLAUDE.md` so Claude reliably uses cognee-memory

**Files:** Modify `C:\Users\trace\.claude\CLAUDE.md`.

**Why now (after smoke test, not before):** If the cognee-memory server doesn't actually work, telling every Claude session to use it would generate failures across unrelated projects. Smoke test gates this update.

- [ ] **Step 9.1: Read current `CLAUDE.md`**

Use the Read tool on `C:/Users/trace/.claude/CLAUDE.md` to confirm current contents and find a good insertion point (after the "Conversation history (episodic-memory)" section, before any project-specific sections).

- [ ] **Step 9.2: Append the cognee-memory section**

Use the Edit tool. Find the trailing line of the episodic-memory section (likely something like the line about NDA/legal privilege material) and add immediately after it (with a blank line separator):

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

**What NOT to commit:**
- Conversation transcripts or the assistant's own speculative reasoning.
- Information already trivially available in the codebase or git history.
- Anything sensitive (credentials, customer PII, NDA material). For sensitive design work, also add the episodic-memory exclusion marker to the conversation.

**How to commit:**
- Call the `cognify` tool with one or two concise sentences. Always lead with the project name (e.g., "CAIMS uses Azure OpenAI for both extraction and embeddings").
- Never call `prune` — that wipes the entire graph. Reserve `prune` for the user.

**When the server is unavailable:**
- If `/mcp` shows `cognee-memory` missing or disconnected, the Docker stack is probably stopped.
- Tell the user: "the cognee-memory server appears to be down — start it with `docker compose up -d` from `C:\dev\CAIMS`."
- Do not silently proceed without long-term memory; surface the gap.

**Relationship to episodic-memory:**
- episodic-memory → searches past *conversation history* (who said what, when).
- cognee-memory → searches a *curated graph of facts and decisions*.
- They complement each other. "What did we do?" → episodic. "What's our convention for X?" → cognee.
```

- [ ] **Step 9.3: Verify Claude reads the new section**

Open a new Claude Code session in any directory:
```bash
cd /tmp && claude
```

Ask:
> What MCP server should you use for long-term memory across sessions, and how does it differ from episodic-memory?

Expected: Claude describes `cognee-memory`, explains the curated-graph vs conversation-history distinction. If Claude doesn't know about cognee-memory, the section may not have been read — check that the file was saved correctly.

`/exit` when done.

**No commit in this task** — `~/.claude/CLAUDE.md` lives outside the CAIMS repo.

---

## Task 10: (Optional) Add `cognee-ui` sidecar

**Skip this task entirely if Task 2.4 returned Outcome B** (image not available).

**Files:** Modify `C:\dev\CAIMS\docker-compose.yml`.

- [ ] **Step 10.1: Add cognee-ui service to compose**

Use the Edit tool to add this service block to `docker-compose.yml` after the `cognee-mcp` service:

```yaml
  cognee-ui:
    image: cognee/cognee-frontend:latest
    container_name: caims-cognee-ui
    restart: unless-stopped
    networks: [cognee_net]
    ports:
      - "127.0.0.1:3000:3000"
    environment:
      NEXT_PUBLIC_API_URL: http://localhost:8001
    depends_on:
      - cognee-mcp
```

(The `NEXT_PUBLIC_API_URL` env var name is a guess based on common Next.js patterns; adjust per Task 2.4 README findings.)

- [ ] **Step 10.2: Validate and start**

```bash
cd C:/dev/CAIMS && docker compose config > /dev/null && docker compose up -d cognee-ui
```

Expected: clean validation, container started.

- [ ] **Step 10.3: Verify the UI loads**

Open `http://localhost:3000` in a browser. Expected: the Cognee UI renders. If it shows a connection error, double-check the API URL env var name against Task 2.4 README.

- [ ] **Step 10.4: Commit**

```bash
cd C:/dev/CAIMS && git add docker-compose.yml && git commit -m "feat: add optional cognee-ui sidecar"
```

---

## Task 11: Write `README.md`

**Files:** Create `C:\dev\CAIMS\README.md`.

- [ ] **Step 11.1: Write the README**

Use the Write tool to create `C:/dev/CAIMS/README.md` with this content:

````markdown
# CAIMS — Cooperative AI Memory System

Local Docker deployment of [Cognee](https://github.com/topoteretes/cognee) with MCP transport for Claude Code, backed by Neo4j and Azure OpenAI Model Router.

See the design doc: [`docs/design/2026-04-30-cognee-mcp-deployment-design.md`](docs/design/2026-04-30-cognee-mcp-deployment-design.md).

## Prerequisites

- Docker Desktop with WSL2 backend
- Claude Code CLI
- Azure OpenAI / Foundry resource in **East US 2** or **Sweden Central** with two deployments:
    1. A Model Router deployment (Balanced mode, subset: gpt-5, gpt-5-mini, gpt-5.2, gpt-4.1)
    2. A `text-embedding-3-large` deployment

## First-time setup

```bash
# 1. Copy the env template and fill in real values
cp .env.example .env
# (edit .env — set LLM_API_KEY, LLM_ENDPOINT, EMBEDDING_API_KEY, EMBEDDING_ENDPOINT,
#  GRAPH_DATABASE_PASSWORD)

# 2. Bring up the stack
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
| Restart MCP only     | `docker compose restart cognee-mcp`                         |
| Tail logs            | `docker compose logs -f cognee-mcp`                         |
| Open Neo4j Browser   | `http://localhost:7474` (user: `neo4j`, pw: from `.env`)   |
| Open Cognee UI (opt) | `http://localhost:3000`                                     |
| Upgrade images       | `docker compose pull && docker compose up -d`               |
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

## Stdio fallback (alternative to SSE)

If SSE causes issues with your Claude Code version, register a stdio variant instead:

```bash
claude mcp remove cognee-memory
claude mcp add --scope user cognee-memory -- \
  docker run -i --rm --network caims_cognee_net \
  -v caims_cognee_data:/app/.cognee --env-file C:\dev\CAIMS\.env \
  cognee/cognee-mcp:latest
```

This trades fast warm queries for cleaner per-session lifecycle.
````

- [ ] **Step 11.2: Commit**

```bash
cd C:/dev/CAIMS && git add README.md && git commit -m "docs: add README quickstart"
```

---

## Task 12: Final verification + tag

**Files:** None modified.

- [ ] **Step 12.1: Run the full smoke test from spec**

Execute the **Verification (smoke test)** section of the spec end-to-end:

1. `docker compose down && docker compose up -d` (full restart cycle).
2. `docker compose ps` — all healthy.
3. `http://localhost:7474` loads, login succeeds.
4. `http://localhost:3000` loads (if cognee-ui included).
5. `claude mcp list` shows `cognee-memory` connected.
6. New Claude Code session — call cognify with a test sentence.
7. Different directory, new Claude Code session — call search and verify retrieval.
8. Neo4j Browser shows the new nodes.

If any step fails, open an issue or note in the scratch notes file and fix before tagging.

- [ ] **Step 12.2: Tag the release**

```bash
cd C:/dev/CAIMS && git tag -a v0.1.0 -m "First working deployment: Cognee + Neo4j + MCP/SSE on Azure OpenAI Model Router"
```

- [ ] **Step 12.3: Verify the tag**

```bash
cd C:/dev/CAIMS && git tag -l && git log --oneline -10
```

Expected: `v0.1.0` listed; commit history shows progression from initial spec through final README.

---

## Definition of Done

- [ ] `docker compose up -d` from `C:\dev\CAIMS` brings all services healthy.
- [ ] Neo4j Browser at `http://localhost:7474` is reachable and shows ingested knowledge.
- [ ] Claude Code in any directory sees `cognee-memory` as connected with cognify/search tools available.
- [ ] A fact ingested in one Claude Code session is retrievable in a fresh session in a different directory.
- [ ] Global `~/.claude/CLAUDE.md` includes the cognee-memory guidance and a fresh Claude Code session can describe the tool when asked.
- [ ] Repo tagged `v0.1.0` with all working files committed.

---

## Things explicitly NOT in this plan (deferred)

These are real future work but outside scope of v0.1.0:

- LAN / multi-host access (would need TLS, auth, port unbinding).
- Backup automation / scheduled snapshots.
- Migrating vectors from embedded LanceDB to Azure Postgres + pgvector.
- Memory pruning policies (when/how to forget old graph entries).
- Multi-graph isolation (one graph per project vs one shared graph).
