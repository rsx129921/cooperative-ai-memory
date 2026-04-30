#!/usr/bin/env bash
# preload-cognee-context.sh
# SessionStart hook: emit a Markdown summary of cognee entities matching
# the current project name. Silent on every failure path.

set -u

# 0. Resolve script's own directory so the hook works regardless of where CAIMS is cloned
SCRIPT_DIR="$(cd "$(dirname "$(realpath "$0")")" && pwd)"
CAIMS_HOME="$(cd "$SCRIPT_DIR/.." && pwd)"

# 1. Resolve project name from cwd (or CLAUDE_PROJECT_DIR if Claude Code passes it)
PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$PWD}"
PROJECT=$(basename "$PROJECT_DIR")
[[ -z "$PROJECT" ]] && exit 0

# 2. Locate CAIMS .env (Neo4j creds) — sits next to this hook's parent dir
ENV_FILE="$CAIMS_HOME/.env"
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
