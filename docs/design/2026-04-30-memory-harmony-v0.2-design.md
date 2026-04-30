# Memory Harmony — v0.2 Design

> _Originally drafted during private development; preserved here as design reference._

**Status:** Draft for review
**Date:** 2026-04-30
**Owner:** rsx129921
**Builds on:** [`2026-04-30-cognee-mcp-deployment-design.md`](./2026-04-30-cognee-mcp-deployment-design.md) (v0.1)

## Goals

- Three memory systems (cognee, episodic, native auto-memory) operate as **complementary peers with distinct, non-overlapping roles**, eliminating the "I told it to remember X — where did it land?" friction.
- **Cognee feels as automatic as episodic** at session start: relevant cognee context for the current project is preloaded into every Claude Code session via a SessionStart hook, with no per-session Azure cost.
- Routing/search rules are codified in **global `~/.claude/CLAUDE.md`** so they apply to every project, every session, on every machine where the user runs Claude Code.
- **Strict no-overlap**: each kind of fact has exactly one canonical home, preventing the "same fact in two places that drift apart" failure mode.

## Non-goals

- Bulk distillation of episodic content into cognee (deferred to v0.3 — value depends on having real cognee usage to validate the patterns first).
- Modifying episodic-memory's behavior. It already works correctly; v0.2 only teaches Claude when to prefer it over the others.
- Auto-cognify hooks (e.g., parsing conversations for "we decided X" and writing to cognee automatically). Heuristics here are inherently fuzzy and either misfire too eagerly or too rarely; the v0.1 CLAUDE.md already instructs Claude to proactively offer end-of-session distillation.
- Cross-machine sync of cognee. The Docker stack is local-only by design.

## Architecture

```
┌────────────────────────────────────────────────────────────────────┐
│  Global ~/.claude/CLAUDE.md                                        │
│   ├─ existing v0.1: episodic + cognee sections                     │
│   └─ NEW v0.2: "Memory routing & search strategy" section          │
│      • Decision matrix: where to write                             │
│      • Decision matrix: where to search                            │
│      • Strict no-overlap rule                                      │
└────────────────────────────────────────────────────────────────────┘
                              │
       ┌──────────────────────┼──────────────────────┐
       ▼                      ▼                      ▼
  ┌─────────┐           ┌─────────┐           ┌──────────┐
  │ Native  │           │ Cognee  │           │ Episodic │
  │ memory  │           │   MCP   │           │   MCP    │
  │ (files) │           │ (graph) │           │ (chat)   │
  └─────────┘           └────┬────┘           └────┬─────┘
                             │                     │
                             │                     │
       ┌─────────────────────┘                     │
       │                                           │
       │  ┌─────────────────────────────────────┐  │
       └──│ NEW: SessionStart hook              │  │
          │  C:\dev\CAIMS\hooks\                │  │
          │      preload-cognee-context.sh      │  │
          │  • basename $PWD → project name     │  │
          │  • HTTP POST Neo4j /tx/commit       │  │
          │  • Cypher: top entities by name     │  │
          │  • Markdown to stdout (injected)    │  │
          │  • Silent fail if cognee/neo4j down │  │
          │  • <1s, $0 (no LLM call)            │  │
          └─────────────────────────────────────┘  │
                                                   │
       ┌───────────────────────────────────────────┘
       │  EXISTING: SessionStart hook (episodic-memory plugin)
       │   episodic-memory.js sync --background
       │   (already wired, no changes)
       └────────────────────────────────────────────
```

## The routing matrix (additions to global CLAUDE.md)

The new section appended to `~/.claude/CLAUDE.md`:

```markdown
## Memory routing & search strategy (cognee + episodic + native)

You have THREE memory systems available. They have distinct roles. Use them deliberately, not interchangeably. **Strict no-overlap rule: every fact has exactly one canonical home.** If you write a fact to one system, do NOT also write it to another.

### Where to WRITE

| What you're saving | Goes to | Why |
|---|---|---|
| User's role, durable preferences, current focus | **Native auto-memory** (`user` type) | Loaded into context every session. |
| User feedback ("stop doing X", "always do Y") | **Native** (`feedback` type) | Influences ALL future sessions. |
| External system reference ("bugs are tracked in Linear FOO") | **Native** (`reference` type) | Quick lookup, low volume. |
| Project status, deadline, milestone | **Native** (`project` type) | Time-sensitive, churn-y, doesn't need a graph. |
| Architecture, design decision, convention, pattern | **Cognee** (`cognify` MCP tool) | Benefits from typed graph relationships. |
| Resolved bug → reusable root cause + fix pattern | **Cognee** | Cross-project value, accumulates. |
| Domain knowledge that grows over time (FortiGate IPsec specifics, etc.) | **Cognee** | Volume can grow because it's queried, not always-loaded. |
| Raw conversation content | **Episodic** (already automatic) | Handled by SessionStart sync hook; no manual action. |

### Where to SEARCH

| Question type | Search where | Tool / approach |
|---|---|---|
| "What did we discuss about X?" / "What did we say last week?" | **Episodic** | `episodic_memory_search` (single string or 2-5 concepts array) |
| "What's our convention for X?" / "What did we decide about Y?" | **Cognee** | `search` with `search_type=GRAPH_COMPLETION` |
| User profile, preferences, durable rules | **Native** (already in context) | Read MEMORY.md and the referenced memory files; no search tool needed. |
| Don't know which | **Cognee first** (curated → crisp answer); fall back to **Episodic** if cognee returns empty (raw → broader recall). |

### Why these rules

- **Native is loaded every session.** Use it for things every session needs (user identity, feedback, project status). Volume must stay small or session prompt bloats.
- **Cognee builds a graph from atomic facts.** Use it for things that benefit from typed relationships ("X depends on Y", "Z is the reason for W"). Volume can grow large because it's queried, not always-loaded.
- **Episodic stores raw conversation history.** Use it when you need to know who said what or recover context from a specific past session.

### When in doubt

- Default to **cognee for project content**, **native for user content**. Never default to "save to both".
- If genuinely ambiguous, ask the user: "Should this go to cognee (long-term project knowledge) or native auto-memory (always-loaded preference)?"
```

## SessionStart hook spec

### File

**Path:** `C:\dev\CAIMS\hooks\preload-cognee-context.sh`

**Shell:** Bash, executes under git-bash on Windows (already in use elsewhere in the user's setup).

### Behavior

1. **Resolve project name**: `PROJECT=$(basename "${CLAUDE_PROJECT_DIR:-$PWD}")`. If empty (running outside any project), exit silently.
2. **Cognee health check**: `curl -m 1 -sf -o /dev/null http://localhost:8001/health` — if nonzero exit, the hook exits silently (no error, no output).
3. **Read Neo4j credentials**: `source C:/dev/CAIMS/.env` (variables `GRAPH_DATABASE_PASSWORD`, `GRAPH_DATABASE_USERNAME`). If `.env` not readable, exit silently.
4. **Query Neo4j** via HTTP transaction API:
   ```bash
   RESPONSE=$(curl -sS -m 3 \
     -u "${GRAPH_DATABASE_USERNAME}:${GRAPH_DATABASE_PASSWORD}" \
     -H "Content-Type: application/json" \
     -d "{\"statements\":[{
           \"statement\":\"MATCH (n:\`__Node__\`:Entity) WHERE toLower(n.name) CONTAINS toLower(\$project) OR toLower(n.description) CONTAINS toLower(\$project) RETURN n.name AS name, n.description AS desc ORDER BY n.created_at DESC LIMIT 10\",
           \"parameters\":{\"project\":\"${PROJECT}\"}
         }]}" \
     http://localhost:7474/db/neo4j/tx/commit)
   ```
5. **Parse and format**: extract rows from JSON. If zero rows → exit silently (no preload to add). If 1+ rows → output Markdown:
   ```markdown
   ## Cognee context for <PROJECT>

   Top entities related to this project (from knowledge graph):
   - **<name>**: <desc>
   - **<name>**: <desc>
   ...

   For deeper queries, use the cognee-memory MCP `search` tool with `search_type=GRAPH_COMPLETION`.
   ```

### Cost & latency

- **Per session: ~$0.00** (no LLM call, just a Cypher graph query).
- **Latency: <500ms typical**, <3s pathological. Hook timeout protections guarantee no startup hang even if Neo4j is unresponsive.

### Failure modes (all silent)

- Cognee/Neo4j not running → silent exit (the most common case for non-CAIMS projects).
- `.env` not present → silent exit.
- Neo4j returns malformed JSON → silent exit.
- Zero matching entities → silent exit (no preload spam).

The hook NEVER outputs an error message that would clutter Claude's context. Failures are detectable only by the absence of the "Cognee context for X" block.

## Hook installer

### File

**Path:** `C:\dev\CAIMS\hooks\install-hooks.sh`

### Behavior

1. Check if `~/.claude/settings.json` exists. If not, create it with `{}`.
2. Read existing `settings.json`.
3. Use `jq` to merge in the SessionStart hook entry:
   ```json
   {
     "hooks": {
       "SessionStart": [
         {
           "matcher": "startup|resume|clear",
           "hooks": [
             {
               "type": "command",
               "command": "bash C:/dev/CAIMS/hooks/preload-cognee-context.sh",
               "async": false
             }
           ]
         }
       ]
     }
   }
   ```
4. **Pre-modification confirmation**: print proposed change diff and ask for `y/n` before writing. Always.
5. Write back. Confirm success.

### Symmetry

`uninstall-hooks.sh` removes the entry by name. Same confirmation flow.

### Why bash + jq

- Bash works in git-bash on Windows, matches the rest of the user's tooling.
- `jq` is the canonical JSON manipulator for shell — handles merging existing config without clobbering.

### Why not append to settings.json blindly

`~/.claude/settings.json` is user-shared config used by every Claude Code session. Modifying it without confirmation is the kind of thing the user's autonomy guidance specifically warns against ("modifies shared systems"). Confirmation prompt is mandatory even when the rest of the script runs fine.

## Repo additions

```
C:\dev\CAIMS\
├── hooks/                                                       (NEW)
│   ├── preload-cognee-context.sh                                (NEW)
│   ├── install-hooks.sh                                         (NEW)
│   └── uninstall-hooks.sh                                       (NEW)
├── docs/design/
│   └── 2026-04-30-memory-harmony-v0.2-design.md                 (NEW — this file)
├── docs/plans/
│   └── 2026-04-30-memory-harmony-v0.2.md                        (NEW — created by writing-plans)
├── README.md                                                     (UPDATE — add v0.2 install + ops section)
└── ... (v0.1 files unchanged)
```

## Files modified outside the repo (gated on user confirmation)

- `~/.claude/CLAUDE.md` — append "Memory routing & search strategy" section.
- `~/.claude/settings.json` — add SessionStart hook entry (only via `install-hooks.sh` with confirmation).

## Lifecycle & operations

| Action | Command |
|---|---|
| Install hooks | `bash C:/dev/CAIMS/hooks/install-hooks.sh` |
| Uninstall hooks | `bash C:/dev/CAIMS/hooks/uninstall-hooks.sh` |
| Test hook output (any project) | `cd <some-project> && bash C:/dev/CAIMS/hooks/preload-cognee-context.sh` |
| Verify hook in `settings.json` | `jq '.hooks.SessionStart' ~/.claude/settings.json` |
| Disable temporarily | Comment out the entry in `settings.json` (or run uninstall) |

## Verification (becomes implementation acceptance checklist)

1. **Routing rules in CLAUDE.md** — open a fresh Claude session in any directory, ask: *"Where would you save the fact that I prefer kebab-case for filenames?"* → Claude answers "native auto-memory as user feedback".
2. **Routing rules — cognee side** — same session, ask: *"Where would you save the fact that CAIMS uses Neo4j as the graph backend?"* → Claude answers "cognee".
3. **No-overlap rule** — ask Claude to remember something, then re-ask in the same session whether it should also be in another system. Claude should refuse and explain the no-overlap rule.
4. **SessionStart preload — CAIMS project** — `cd C:/dev/CAIMS && claude`. Within the first message, ask Claude *"What do you already know about this project from cognee context?"*. Claude lists the entities ingested in v0.1 (CAIMS, Cognee, gpt-5.4, Neo4j, etc.) without needing to call `search`.
5. **SessionStart preload — non-CAIMS project** — `cd C:/Users/trace && claude`. The hook runs, finds no matching entities, outputs nothing. Claude does not see (and does not mention) any cognee preload. Verifies silent-fail behavior.
6. **Hook resilience** — `docker compose down`, then `cd C:/dev/CAIMS && claude`. Hook exits silently. Claude session starts cleanly with no error noise.
7. **Search routing** — ask Claude *"What did we discuss about Azure Foundry endpoint URL formats last session?"* → Claude calls episodic. Ask *"What's the convention for storing the Neo4j password?"* → Claude calls cognee.

## Failure modes documented in README

| Symptom | Cause | Fix |
|---|---|---|
| SessionStart shows no cognee context for CAIMS | Stack down, or no cognified entities yet for the project | `docker compose ps`; cognify a fact and retry |
| Claude writes to two systems anyway | Global CLAUDE.md not loaded (e.g., session predates the edit) | Restart the session; re-verify with the routing probe questions |
| Hook errors aren't visible | By design — silent fail | Run hook standalone for diagnosis: `bash C:/dev/CAIMS/hooks/preload-cognee-context.sh` |
| `install-hooks.sh` says "no jq" | `jq` not installed in user's shell | Install via `winget install jqlang.jq` (Windows) or use the manual edit path documented in the script |
| Neo4j password rotated, hook stops returning data | Hook reads `.env` at every invocation; user just updated `.env`? | Re-source / restart hook — should pick up automatically. Diagnose by running standalone. |

## Security posture

- The hook executes on **every Claude Code session start**, on the user's local machine. It only makes loopback HTTP calls (`localhost:7474` for Neo4j, `localhost:8001` for cognee health check). No outbound traffic.
- The hook reads Neo4j credentials from `C:\dev\CAIMS\.env` (already gitignored). Never logs credentials.
- The hook output is injected into Claude's context as a system note. Treat the output as conversation content for security purposes — don't include sensitive entity descriptions in cognee that you wouldn't want appearing in an episodic-archived session.
- `install-hooks.sh` modifies `~/.claude/settings.json` (a shared user config) ONLY with explicit y/n confirmation. Default-decline if input is non-interactive.

## Open questions (resolve during implementation)

1. **Hook environment variable for project dir.** Claude Code passes `CLAUDE_PROJECT_DIR` in some hook contexts and not others. The hook should fall back to `$PWD` if `CLAUDE_PROJECT_DIR` isn't set. Verify which is reliably populated for SessionStart on Windows.
2. **`jq` availability.** If `jq` isn't on the user's PATH, `install-hooks.sh` should detect that and either: (a) print exact manual instructions for editing `settings.json`, or (b) fall back to a Python one-liner if Python is available. Decide at implementation time.
3. **Project-name fuzzy matching.** Initial impl uses literal substring match (`toLower(n.name) CONTAINS toLower($project)`). If users have projects with very generic names (e.g., a project literally named `app`), this will return too many hits. Defer fuzzy/scoped matching until proven needed.
4. **Maximum preload size.** 10 entities per session is the initial cap. If real-world usage shows context bloat, lower; if usage shows missed context, raise. Defer tuning until we have data.
