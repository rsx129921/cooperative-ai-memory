#!/usr/bin/env bash
# install-hooks.sh
# Merges the CAIMS SessionStart hook into ~/.claude/settings.json.
# Idempotent: re-running detects the existing entry and exits without duplicating.
# Always backs up settings.json before writing.

set -e

# Resolve the install script's own location so we point at the sibling hook
# regardless of where CAIMS was cloned. The path written into settings.json
# is the absolute resolved path — stable across future shells whether or not
# the user has $CAIMS_HOME exported.
SCRIPT_DIR="$(cd "$(dirname "$(realpath "$0")")" && pwd)"
SETTINGS="$HOME/.claude/settings.json"
HOOK_PATH="$SCRIPT_DIR/preload-cognee-context.sh"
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

# Merge (mktemp template next to target so mv stays an atomic intra-filesystem rename on Windows)
TMP=$(mktemp "$SETTINGS.tmp.XXXXXX")
jq --argjson new "$NEW_ENTRY" '
    .hooks.SessionStart = ((.hooks.SessionStart // []) + [$new])
' "$SETTINGS" > "$TMP" && mv "$TMP" "$SETTINGS"

echo "Installed."
echo "Verify with: jq '.hooks.SessionStart' $SETTINGS"
