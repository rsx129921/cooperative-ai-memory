#!/usr/bin/env bash
# uninstall-hooks.sh
# Removes the CAIMS SessionStart hook from ~/.claude/settings.json.
# Always backs up before writing.

set -e

# Resolve the uninstall script's own location to identify which hook entry
# in settings.json belongs to this CAIMS clone.
SCRIPT_DIR="$(cd "$(dirname "$(realpath "$0")")" && pwd)"
SETTINGS="$HOME/.claude/settings.json"
HOOK_PATH="$SCRIPT_DIR/preload-cognee-context.sh"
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
TMP=$(mktemp "$SETTINGS.tmp.XXXXXX")
jq --arg cmd "$HOOK_CMD" '
    .hooks.SessionStart = (
        (.hooks.SessionStart // []) | map(select(all(.hooks[]?.command // ""; . != $cmd)))
    )
' "$SETTINGS" > "$TMP" && mv "$TMP" "$SETTINGS"

echo "Removed."
echo "Verify with: jq '.hooks.SessionStart' $SETTINGS"
