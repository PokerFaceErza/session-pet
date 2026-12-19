#!/bin/bash
# Removes Session Pet: the app, the hook, its settings.json entries and the login item.
# Your other hooks and settings are left alone (settings.json is backed up first).
set -euo pipefail

SETTINGS="$HOME/.claude/settings.json"

pkill -x SessionPet 2>/dev/null || true
rm -rf "$HOME/Applications/Session Pet.app"
rm -f "$HOME/.claude/hooks/session-pet-hook.py"
rm -f "$HOME/Library/LaunchAgents/local.sessionpet.plist"
rm -f "$HOME/.claude/pet/inbox.jsonl" "$HOME/.claude/pet/alive"
rm -rf "$HOME/.claude/pet/replies"

if [ -f "$SETTINGS" ] && command -v jq >/dev/null 2>&1; then
  cp "$SETTINGS" "$SETTINGS.bak-session-pet-uninstall"
  TMP=$(mktemp)
  jq '
    if .hooks then
      .hooks |= (with_entries(
        .value |= (map(.hooks = ((.hooks // []) | map(select(((.command // "") | contains("session-pet-hook")) | not))))
                   | map(select((.hooks | length) > 0))))
        | with_entries(select((.value | length) > 0)))
      | if (.hooks | length) == 0 then del(.hooks) else . end
    else . end' "$SETTINGS" > "$TMP"
  jq empty "$TMP" && mv "$TMP" "$SETTINGS"
fi

defaults delete local.sessionpet >/dev/null 2>&1 || true
echo "Session Pet removed. (Custom sounds in ~/.claude/pet/sounds were kept.)"
