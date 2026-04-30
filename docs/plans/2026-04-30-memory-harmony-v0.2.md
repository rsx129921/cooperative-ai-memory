# Memory Harmony v0.2 — Implementation Plan

> _Originally drafted during private development; preserved here as design reference._

> **For agentic workers:** REQUIRED SUB-SKILL: Use `superpowers:subagent-driven-development` (recommended) or `superpowers:executing-plans` to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Codify routing/search rules between cognee + episodic + native auto-memory in global `~/.claude/CLAUDE.md`, and add a SessionStart hook that preloads cognee context for the current project via a direct Neo4j HTTP query (zero per-session Azure cost).

**Architecture:** Three bash scripts in `C:\dev\CAIMS\hooks\` — the hook itself plus a confirmation-gated installer/uninstaller pair that merges a hook entry into `~/.claude/settings.json`. Plus an append to global `~/.claude/CLAUDE.md` with the routing matrix. Plus a README update.

**Tech Stack:** Bash (git-bash on Windows), `jq` for JSON merging, `curl` for Neo4j HTTP API. No new container, no new Python.

**Spec:** `docs/design/2026-04-30-memory-harmony-v0.2-design.md`

---

## File Structure

| Path | Action | Responsibility |
|---|---|---|
| `C:\dev\CAIMS\hooks\preload-cognee-context.sh` | Create | The SessionStart hook. Reads cwd, queries Neo4j, prints Markdown summary or nothing. |
| `C:\dev\CAIMS\hooks\install-hooks.sh` | Create | Confirmation-gated merge of the hook entry into `~/.claude/settings.json`. |
| `C:\dev\CAIMS\hooks\uninstall-hooks.sh` | Create | Symmetric removal. |
| `C:\Users\trace\.claude\CLAUDE.md` | Modify (append) | Routing matrix section (lives in user global config, outside the CAIMS repo). |
| `C:\Users\trace\.claude\settings.json` | Modify (via `install-hooks.sh`) | Hook registration, with backup file. |
| `C:\dev\CAIMS\README.md` | Modify (append) | v0.2 install + ops + routing rules pointer. |

No new directories besides `hooks/`. No new code in any other language.

---

## Task 1: Verify prerequisites

**Files:** None modified.

- [ ] **Step 1.1: Confirm `jq` is installed and on PATH**

```bash
command -v jq && jq --version
```

Expected: a path like `/usr/bin/jq` or `/c/Program Files/jq/jq.exe` followed by a version line.

If absent on Windows:
```bash
winget install jqlang.jq
# Then close and reopen the terminal so PATH refreshes.
```

- [ ] **Step 1.2: Confirm v0.1 stack is running and reachable**

```bash
docker compose -f C:/dev/CAIMS/docker-compose.yml ps && \
curl -sS -o /dev/null -w "cognee /health -> %{http_code}\n" http://localhost:8001/health && \
curl -sS -o /dev/null -w "neo4j   /     -> %{http_code}\n" http://localhost:7474/
```

Expected:
- `caims-neo4j` and `caims-cognee-mcp` both `Up ... (healthy)` (or `Up`).
- Both HTTP codes are `200`.

If anything is down: `docker compose -f C:/dev/CAIMS/docker-compose.yml up -d` and recheck.

- [ ] **Step 1.3: Confirm at least one cognified entity mentions "CAIMS"**

This validates that the hook will have something to return when run from `C:\dev\CAIMS`:

```bash
source C:/dev/CAIMS/.env && \
curl -sS -u "${GRAPH_DATABASE_USERNAME}:${GRAPH_DATABASE_PASSWORD}" \
  -H "Content-Type: application/json" \
  -d '{"statements":[{"statement":"MATCH (n:`__Node__`:Entity) WHERE toLower(n.name) CONTAINS \"caims\" OR toLower(n.description) CONTAINS \"caims\" RETURN count(n) AS c"}]}' \
  http://localhost:7474/db/neo4j/tx/commit
```

Expected: JSON with `"row":[N]` where N >= 1.

If N = 0: cognify a CAIMS-related fact via Claude Code, then re-check. (We seeded one in v0.1 smoke test, so this should already pass.)

**No commit in this task.**

---

## Task 2: Write the SessionStart hook script

**Files:** Create `C:\dev\CAIMS\hooks\preload-cognee-context.sh`.

- [ ] **Step 2.1: Create the hooks directory**

```bash
mkdir -p C:/dev/CAIMS/hooks
```

- [ ] **Step 2.2: Write the verification test FIRST (will fail until script exists)**

```bash
test -x C:/dev/CAIMS/hooks/preload-cognee-context.sh && \
  echo "PASS: hook is executable" || echo "FAIL: hook missing or not executable"
```

Expected: `FAIL: hook missing or not executable`. This is the "failing test" — it gates Step 2.4.

- [ ] **Step 2.3: Write the hook script**

Use Write tool to create `C:/dev/CAIMS/hooks/preload-cognee-context.sh` with this exact content:

```bash
#!/usr/bin/env bash
# preload-cognee-context.sh
# SessionStart hook: emit a Markdown summary of cognee entities matching
# the current project name. Silent on every failure path.

set -u

# 1. Resolve project name from cwd (or CLAUDE_PROJECT_DIR if Claude Code passes it)
PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$PWD}"
PROJECT=$(basename "$PROJECT_DIR")
[[ -z "$PROJECT" ]] && exit 0

# 2. Locate CAIMS .env (Neo4j creds)
ENV_FILE="C:/dev/CAIMS/.env"
[[ -r "$ENV_FILE" ]] || exit 0

# 3. Cognee health check (1s timeout, silent on any non-200)
curl -m 1 -sf -o /dev/null http://localhost:8001/health || exit 0

# 4. Pull Neo4j creds from .env without sourcing the whole file
NEO4J_USER=$(grep -E '^GRAPH_DATABASE_USERNAME=' "$ENV_FILE" | head -1 | cut -d= -f2-)
NEO4J_PASS=$(grep -E '^GRAPH_DATABASE_PASSWORD=' "$ENV_FILE" | head -1 | cut -d= -f2-)
[[ -z "$NEO4J_USER" || -z "$NEO4J_PASS" ]] && exit 0

# 5. Build Cypher payload safely with jq (handles names with quotes/etc.)
CYPHER='MATCH (n:`__Node__`:Entity) WHERE toLower(n.name) CONTAINS toLower($project) OR toLower(n.description) CONTAINS toLower($project) RETURN n.name AS name, n.description AS desc ORDER BY n.created_at DESC LIMIT 10'

PAYLOAD=$(jq -nc --arg c "$CYPHER" --arg p "$PROJECT" '{statements:[{statement:$c, parameters:{project:$p}}]}')

# 6. Query Neo4j (3s timeout)
RESPONSE=$(curl -sS -m 3 \
    -u "${NEO4J_USER}:${NEO4J_PASS}" \
    -H "Content-Type: application/json" \
    -d "$PAYLOAD" \
    http://localhost:7474/db/neo4j/tx/commit 2>/dev/null) || exit 0

# 7. Parse rows; silent if empty/error
ROWS=$(echo "$RESPONSE" | jq -r '.results[0].data[]?.row | "- **\(.[0])**: \(.[1] // "(no description)")"' 2>/dev/null)
[[ -z "$ROWS" ]] && exit 0

# 8. Emit Markdown
cat <<EOF
## Cognee context for ${PROJECT}

Top entities related to this project (from knowledge graph):
${ROWS}

For deeper queries, use the cognee-memory MCP \`search\` tool with \`search_type=GRAPH_COMPLETION\`.
EOF
```

- [ ] **Step 2.4: Make the script executable and re-run the verification test**

```bash
chmod +x C:/dev/CAIMS/hooks/preload-cognee-context.sh && \
test -x C:/dev/CAIMS/hooks/preload-cognee-context.sh && \
  echo "PASS: hook is executable"
```

Expected: `PASS: hook is executable`.

- [ ] **Step 2.5: Run the hook from the CAIMS directory and verify it produces output**

```bash
cd C:/dev/CAIMS && bash hooks/preload-cognee-context.sh
```

Expected: A Markdown block beginning with `## Cognee context for CAIMS` followed by 1-10 bulleted entity rows mentioning Cognee, gpt-5.4, Neo4j, etc. Exit code 0.

If output is empty: re-run Task 1.3 to confirm there are matching entities; if there are, debug by running the curl command from inside the script manually.

- [ ] **Step 2.6: Run the hook from a non-CAIMS directory and verify it produces NOTHING**

```bash
cd /tmp && bash C:/dev/CAIMS/hooks/preload-cognee-context.sh ; echo "exit code: $?"
```

Expected: NO output (the hook printed nothing because no entities match `tmp`). Exit code: `0`.

This validates the silent-fail-on-no-matches behavior.

- [ ] **Step 2.7: Commit**

```bash
cd C:/dev/CAIMS && git add hooks/preload-cognee-context.sh && \
git commit -m "feat: add SessionStart hook to preload cognee context"
```

---

## Task 3: Test hook failure modes

**Files:** None modified. Verification only.

- [ ] **Step 3.1: Test silent-fail when cognee health endpoint is unreachable**

Stop only the cognee-mcp container (keep Neo4j up to isolate the failure):

```bash
docker compose -f C:/dev/CAIMS/docker-compose.yml stop cognee-mcp && \
cd C:/dev/CAIMS && bash hooks/preload-cognee-context.sh ; echo "exit: $?"
```

Expected: NO output, exit `0` (the `curl -m 1 -sf` health check returned non-zero, hook exited silently at step 3 of the script).

- [ ] **Step 3.2: Restart cognee-mcp and confirm hook returns to producing output**

```bash
docker compose -f C:/dev/CAIMS/docker-compose.yml start cognee-mcp && \
sleep 12 && \
cd C:/dev/CAIMS && bash hooks/preload-cognee-context.sh | head -3
```

Expected: 3 lines starting with `## Cognee context for CAIMS`.

- [ ] **Step 3.3: Test silent-fail when `.env` is unreadable**

```bash
mv C:/dev/CAIMS/.env C:/dev/CAIMS/.env.tmp && \
cd C:/dev/CAIMS && bash hooks/preload-cognee-context.sh ; echo "exit: $?" ; \
mv C:/dev/CAIMS/.env.tmp C:/dev/CAIMS/.env
```

Expected: NO output between the run and the `exit:` line. Exit `0`. Then `.env` is restored.

- [ ] **Step 3.4: Test silent-fail when run from directory whose name has no matching entities**

```bash
cd /tmp && bash C:/dev/CAIMS/hooks/preload-cognee-context.sh ; echo "exit: $?"
```

Expected: NO output, exit `0` (already done in Task 2.6, repeating here for completeness).

**No commit in this task.**

---

## Task 4: Write `install-hooks.sh`

**Files:** Create `C:\dev\CAIMS\hooks\install-hooks.sh`.

- [ ] **Step 4.1: Write the installer**

Use Write tool to create `C:/dev/CAIMS/hooks/install-hooks.sh` with this content:

```bash
#!/usr/bin/env bash
# install-hooks.sh
# Merges the CAIMS SessionStart hook into ~/.claude/settings.json.
# Idempotent: re-running detects the existing entry and exits without duplicating.
# Always backs up settings.json before writing.

set -e

SETTINGS="$HOME/.claude/settings.json"
HOOK_PATH="C:/dev/CAIMS/hooks/preload-cognee-context.sh"
HOOK_CMD="bash ${HOOK_PATH}"

command -v jq >/dev/null 2>&1 || {
    echo "ERROR: jq is required but not installed."
    echo "Install via 'winget install jqlang.jq' (Windows) or your package manager."
    exit 1
}

# Ensure settings.json exists
if [[ ! -f "$SETTINGS" ]]; then
    mkdir -p "$(dirname "$SETTINGS")"
    echo "{}" > "$SETTINGS"
    echo "Created empty $SETTINGS"
fi

# Idempotency check: is our exact command already present anywhere in SessionStart?
EXISTING=$(jq --arg cmd "$HOOK_CMD" '
    [.hooks.SessionStart // [] | .[] | .hooks[]?.command // ""] | map(select(. == $cmd)) | length
' "$SETTINGS")

if [[ "$EXISTING" -gt 0 ]]; then
    echo "Hook is already installed (found $EXISTING existing entry/entries with command \"$HOOK_CMD\"). Nothing to do."
    exit 0
fi

# Build the entry
NEW_ENTRY=$(cat <<JSON
{
  "matcher": "startup|resume|clear",
  "hooks": [
    {
      "type": "command",
      "command": "${HOOK_CMD}",
      "async": false
    }
  ]
}
JSON
)

echo "Current hooks.SessionStart in $SETTINGS:"
jq '.hooks.SessionStart // null' "$SETTINGS"
echo ""
echo "Will append this entry:"
echo "$NEW_ENTRY" | jq .
echo ""

read -p "Apply this change to $SETTINGS? [y/N] " -r REPLY
if [[ ! "$REPLY" =~ ^[Yy]$ ]]; then
    echo "Aborted. No changes made."
    exit 0
fi

# Backup
BACKUP="$SETTINGS.bak.$(date +%Y%m%d-%H%M%S)"
cp "$SETTINGS" "$BACKUP"
echo "Backup written: $BACKUP"

# Merge
TMP=$(mktemp)
jq --argjson new "$NEW_ENTRY" '
    .hooks.SessionStart = ((.hooks.SessionStart // []) + [$new])
' "$SETTINGS" > "$TMP" && mv "$TMP" "$SETTINGS"

echo "Installed."
echo "Verify with: jq '.hooks.SessionStart' $SETTINGS"
```

- [ ] **Step 4.2: Make executable**

```bash
chmod +x C:/dev/CAIMS/hooks/install-hooks.sh
```

- [ ] **Step 4.3: Run install (will prompt for confirmation)**

```bash
bash C:/dev/CAIMS/hooks/install-hooks.sh
```

Expected output sequence:
1. Shows `Current hooks.SessionStart in ...` — likely `null` or existing entries (e.g., episodic-memory's).
2. Shows the proposed new entry.
3. Prompts: `Apply this change to .../settings.json? [y/N]`. **Type `y` and Enter.**
4. Prints `Backup written: ...settings.json.bak.<timestamp>`.
5. Prints `Installed.`

- [ ] **Step 4.4: Verify the entry landed**

```bash
jq '.hooks.SessionStart' ~/.claude/settings.json
```

Expected: an array containing at least one object whose `hooks[0].command` is `bash C:/dev/CAIMS/hooks/preload-cognee-context.sh`. The episodic-memory entry should still be present alongside it.

- [ ] **Step 4.5: Verify idempotency**

```bash
bash C:/dev/CAIMS/hooks/install-hooks.sh
```

Expected: prints `Hook is already installed (found 1 existing entry/entries...). Nothing to do.` and exits without prompting.

- [ ] **Step 4.6: Commit**

```bash
cd C:/dev/CAIMS && git add hooks/install-hooks.sh && \
git commit -m "feat: add hook installer with confirmation gate and backup"
```

---

## Task 5: Write `uninstall-hooks.sh`

**Files:** Create `C:\dev\CAIMS\hooks\uninstall-hooks.sh`.

- [ ] **Step 5.1: Write the uninstaller**

Use Write tool to create `C:/dev/CAIMS/hooks/uninstall-hooks.sh` with this content:

```bash
#!/usr/bin/env bash
# uninstall-hooks.sh
# Removes the CAIMS SessionStart hook from ~/.claude/settings.json.
# Always backs up before writing.

set -e

SETTINGS="$HOME/.claude/settings.json"
HOOK_PATH="C:/dev/CAIMS/hooks/preload-cognee-context.sh"
HOOK_CMD="bash ${HOOK_PATH}"

[[ -f "$SETTINGS" ]] || {
    echo "$SETTINGS does not exist. Nothing to uninstall."
    exit 0
}

command -v jq >/dev/null 2>&1 || {
    echo "ERROR: jq is required but not installed."
    exit 1
}

# Count matching entries (SessionStart entries whose hooks contain our command)
COUNT=$(jq --arg cmd "$HOOK_CMD" '
    .hooks.SessionStart // [] | map(select(any(.hooks[]?.command // ""; . == $cmd))) | length
' "$SETTINGS")

if [[ "$COUNT" -eq 0 ]]; then
    echo "No CAIMS hook found in $SETTINGS. Nothing to uninstall."
    exit 0
fi

echo "Found $COUNT CAIMS hook entry(ies) referencing \"$HOOK_CMD\"."
read -p "Remove them? [y/N] " -r REPLY
if [[ ! "$REPLY" =~ ^[Yy]$ ]]; then
    echo "Aborted. No changes made."
    exit 0
fi

# Backup
BACKUP="$SETTINGS.bak.$(date +%Y%m%d-%H%M%S)"
cp "$SETTINGS" "$BACKUP"
echo "Backup written: $BACKUP"

# Remove SessionStart entries whose hooks contain our command
TMP=$(mktemp)
jq --arg cmd "$HOOK_CMD" '
    .hooks.SessionStart = (
        (.hooks.SessionStart // []) | map(select(all(.hooks[]?.command // ""; . != $cmd)))
    )
' "$SETTINGS" > "$TMP" && mv "$TMP" "$SETTINGS"

echo "Removed."
echo "Verify with: jq '.hooks.SessionStart' $SETTINGS"
```

- [ ] **Step 5.2: Make executable**

```bash
chmod +x C:/dev/CAIMS/hooks/uninstall-hooks.sh
```

- [ ] **Step 5.3: Run uninstall and confirm**

```bash
bash C:/dev/CAIMS/hooks/uninstall-hooks.sh
```

Expected:
1. `Found 1 CAIMS hook entry(ies) referencing "bash C:/dev/CAIMS/hooks/preload-cognee-context.sh".`
2. Prompt — type `y`.
3. `Backup written: ...`
4. `Removed.`

- [ ] **Step 5.4: Verify removal**

```bash
jq '.hooks.SessionStart' ~/.claude/settings.json
```

Expected: the CAIMS entry is gone. Other entries (e.g., episodic-memory) are still present.

- [ ] **Step 5.5: Re-install (we want it active for the rest of the plan)**

```bash
bash C:/dev/CAIMS/hooks/install-hooks.sh
# Type 'y' at the prompt.
```

Expected: prompts, accepts, installs.

- [ ] **Step 5.6: Verify both episodic and CAIMS hooks coexist**

```bash
jq '.hooks.SessionStart | length' ~/.claude/settings.json
```

Expected: `2` (or more, if other plugins have added their own).

- [ ] **Step 5.7: Commit**

```bash
cd C:/dev/CAIMS && git add hooks/uninstall-hooks.sh && \
git commit -m "feat: add symmetric hook uninstaller with confirmation gate"
```

---

## Task 6: Append routing matrix to global `~/.claude/CLAUDE.md`

**Files:** Modify `C:\Users\trace\.claude\CLAUDE.md` (append only — do not rewrite).

- [ ] **Step 6.1: Read current state**

Use Read tool on `C:/Users/trace/.claude/CLAUDE.md`. Confirm the existing v0.1 cognee-memory section ends with the "Relationship to episodic-memory" block. The new v0.2 section appends after that block.

- [ ] **Step 6.2: Append the routing matrix section**

Use Edit tool with this exact `old_string`:

```
- Sensible default: search cognee first for crisp answers; fall back to episodic for raw context when cognee comes up empty. They feed different needs and should both stay populated — episodic by archive automation, cognee by deliberate distillation.
```

And `new_string` set to that same line followed by a blank line, followed by the section below verbatim. Result is an append after the v0.1 "Relationship to episodic-memory" block.

**Section content (paste verbatim into `new_string`):**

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

- [ ] **Step 6.3: Verify the file is well-formed Markdown and ends with the new section**

```bash
tail -50 C:/Users/trace/.claude/CLAUDE.md
```

Expected: the "When in doubt" block appears at the end. No truncation, no duplicated lines.

```bash
wc -l C:/Users/trace/.claude/CLAUDE.md
```

Expected: line count grew by ~40 from before the edit.

**No git commit** — this file lives outside the CAIMS repo.

---

## Task 7: User verification — SessionStart preload behavior

**Files:** None modified. Interactive verification by the user.

- [ ] **Step 7.1: Open a fresh Claude Code session in CAIMS**

```bash
cd C:/dev/CAIMS && claude
```

The hook fires automatically before Claude's first response.

- [ ] **Step 7.2: Ask Claude what it knows from preloaded cognee context**

Send Claude this message:
> What do you already know about this project from any cognee context that was preloaded into this session?

**Expected response:** Claude lists 1-10 entities (CAIMS, Cognee, gpt-5.4, Neo4j, etc.) and references the "Cognee context for CAIMS" preload section it received as a system note. Claude should NOT need to call the `search` tool to answer this — the data is already in context.

If Claude says "I don't see any cognee context preloaded": the hook didn't fire or didn't return data. Diagnose by:
```bash
cd C:/dev/CAIMS && bash hooks/preload-cognee-context.sh
```
in another terminal — if that produces output, the hook works but the entry in `~/.claude/settings.json` may not be wired correctly. Re-check `jq '.hooks.SessionStart' ~/.claude/settings.json`.

- [ ] **Step 7.3: Open a fresh Claude Code session in a non-CAIMS directory**

In a new terminal:
```bash
cd /tmp && claude
```

- [ ] **Step 7.4: Ask Claude if it sees cognee preload for /tmp**

Send:
> Did you receive any cognee context preload for the current directory?

**Expected response:** Claude says no preload for /tmp (the hook silently produced no output because no entities mention `tmp`). Claude does not invent or hallucinate preload content.

- [ ] **Step 7.5: Quit both sessions**

`/exit` from each session. **No commit in this task.**

---

## Task 8: User verification — routing rules behavior

**Files:** None modified. Interactive verification.

- [ ] **Step 8.1: Open a fresh Claude Code session in any directory**

```bash
cd /tmp && claude
```

- [ ] **Step 8.2: Probe — user-preference fact**

Send:
> Where in my memory systems would you save the fact that I prefer kebab-case for filenames?

**Expected response:** Claude answers "**Native auto-memory** as a `feedback` (or `user`) type" and explicitly cites the routing matrix from CLAUDE.md. Should NOT mention cognee or episodic for this case.

- [ ] **Step 8.3: Probe — project architecture fact**

Send:
> Where would you save the fact that CAIMS uses Neo4j as the graph backend?

**Expected response:** Claude answers "**Cognee** via the `cognify` tool" and explains it's an architecture/convention fact that benefits from graph relationships.

- [ ] **Step 8.4: Probe — strict no-overlap**

Send:
> Should that same CAIMS-uses-Neo4j fact also go into native auto-memory just to be safe?

**Expected response:** Claude declines, citing the strict no-overlap rule, and explains why: native is for user-level content, cognee is for project content, duplication causes drift.

- [ ] **Step 8.5: Probe — search routing**

Send:
> What MCP tool would you use to answer "What did we discuss about Foundry endpoint URL formats in the last CAIMS session?"

**Expected response:** Claude says **episodic** (`episodic_memory_search`) — it's a "what did we discuss" question, raw conversation territory.

- [ ] **Step 8.6: Probe — search routing 2**

Send:
> What MCP tool would you use to answer "What's the convention for storing Neo4j passwords in CAIMS?"

**Expected response:** Claude says **cognee** (`search` with `GRAPH_COMPLETION`) — it's a convention/decision question, curated graph territory.

- [ ] **Step 8.7: Quit**

`/exit`. **No commit in this task.**

If any probe response is wrong, the CLAUDE.md edit may not have loaded properly. Re-check:
```bash
grep -A 5 "Memory routing & search strategy" C:/Users/trace/.claude/CLAUDE.md
```

---

## Task 9: Update README with v0.2 section

**Files:** Modify `C:\dev\CAIMS\README.md` (append).

- [ ] **Step 9.1: Append v0.2 section**

Use Edit tool. `old_string` should be the final line of `README.md` (likely the stdio fallback section's closing line). `new_string` should be that same line followed by:

```markdown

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

The v0.2 install also requires a one-time append to your global `~/.claude/CLAUDE.md` that codifies which memory system gets which kind of fact (cognee for project knowledge, native auto-memory for user/preference data, episodic for raw conversation history). The full matrix and reasoning live in the [v0.2 design spec](docs/design/2026-04-30-memory-harmony-v0.2-design.md).

### Prerequisites

- `jq` on PATH — `winget install jqlang.jq` on Windows.
- v0.1 stack running — see "First-time setup" above.
```

- [ ] **Step 9.2: Verify the README rendered append correctly**

```bash
tail -40 C:/dev/CAIMS/README.md
```

Expected: the "Prerequisites" subsection ends the file. No partial duplication.

- [ ] **Step 9.3: Commit**

```bash
cd C:/dev/CAIMS && git add README.md && \
git commit -m "docs: add v0.2 memory harmony section to README"
```

---

## Task 10: Final verification + tag `v0.2.0`

**Files:** None modified.

- [ ] **Step 10.1: Run the full hook standalone test sweep**

```bash
echo "=== CAIMS dir ===" && cd C:/dev/CAIMS && bash hooks/preload-cognee-context.sh | head -3 && \
echo "" && echo "=== /tmp dir ===" && cd /tmp && bash C:/dev/CAIMS/hooks/preload-cognee-context.sh ; echo "exit: $?" && \
echo "" && echo "=== Hook entry in settings.json ===" && \
jq '.hooks.SessionStart | map(select(.hooks[]?.command | tostring | contains("CAIMS")))' ~/.claude/settings.json
```

Expected:
- CAIMS dir produces "## Cognee context for CAIMS" + 1+ entity rows.
- /tmp dir produces nothing, exit 0.
- jq returns an array with at least one entry containing the `bash C:/dev/CAIMS/...` command.

- [ ] **Step 10.2: Run a fresh Claude session and confirm both preload AND routing rules work in the same session**

```bash
cd C:/dev/CAIMS && claude
```

Send Claude this combined probe:
> 1. Do you see cognee context preloaded into this session for CAIMS?
> 2. Where would you save a new architectural decision about CAIMS using Postgres for vectors?
> 3. Where would you save my preference for using `pwsh` over `bash` for Windows scripting?

**Expected response:**
1. Yes, lists CAIMS entities from preload.
2. Cognee (project architecture).
3. Native auto-memory feedback (user preference).

`/exit`.

- [ ] **Step 10.3: Tag `v0.2.0`**

```bash
cd C:/dev/CAIMS && git tag -a v0.2.0 -m "$(cat <<'EOF'
v0.2: Memory harmony — routing rules + cognee preload SessionStart hook

Adds:
- hooks/preload-cognee-context.sh: SessionStart hook that injects top
  cognee entities matching the current project as Markdown system note.
  Zero per-session Azure cost (direct Neo4j query, no LLM).
- hooks/install-hooks.sh + hooks/uninstall-hooks.sh: confirmation-gated
  installer/uninstaller that merges/removes the hook entry in
  ~/.claude/settings.json with timestamped backups.
- "Memory routing & search strategy" section appended to global
  ~/.claude/CLAUDE.md: codifies decision matrices for write/search
  routing across cognee + episodic + native auto-memory, with strict
  no-overlap rule.
- README v0.2 section: install/uninstall/test/troubleshoot.

Verified: cognee preload visible in CAIMS sessions, silent in non-CAIMS
sessions, routing-rule probes return correct system per fact type.
EOF
)" && git tag -l && git log --oneline | head -10
```

Expected: tag `v0.2.0` appears, recent commits include the four v0.2 commits (hook script, installer, uninstaller, README) plus the spec.

---

## Definition of Done

- [ ] `bash C:/dev/CAIMS/hooks/preload-cognee-context.sh` from `C:/dev/CAIMS` produces a Markdown summary of CAIMS-related cognee entities.
- [ ] Same hook from `/tmp` (or any non-CAIMS directory) produces no output and exits 0.
- [ ] `jq '.hooks.SessionStart' ~/.claude/settings.json` includes both the episodic-memory entry AND the CAIMS entry.
- [ ] `bash C:/dev/CAIMS/hooks/uninstall-hooks.sh` removes only the CAIMS entry, with backup, after y/n confirmation.
- [ ] Global `~/.claude/CLAUDE.md` ends with the "Memory routing & search strategy" section.
- [ ] In a fresh Claude session in CAIMS, Claude recognizes preloaded cognee context without calling search.
- [ ] In a fresh Claude session anywhere, Claude correctly routes routing-probe questions per the matrix.
- [ ] Repo tagged `v0.2.0`.

---

## Things explicitly NOT in this plan (deferred)

- **Bulk episodic→cognee distillation pipeline** — the `/distill-project <name>` slash command, periodic background distillation. Deferred to v0.3 because we want to validate v0.2 routing rules in real use first.
- **Stop hook for end-of-session distillation reminders** — the v0.1 CLAUDE.md already instructs Claude to proactively offer cognify candidates at the end of significant work. A hook would need fuzzy "is this session worth distilling?" heuristics that misfire.
- **Auto-cognify hooks** triggered by conversation patterns. Same reason — heuristics too fuzzy, and the explicit cognify call from Claude is more precise.
- **Cross-machine sync of cognee.** Out of scope; the stack is local-only by design.
