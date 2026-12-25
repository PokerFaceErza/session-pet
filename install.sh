#!/bin/bash
# Installs Session Pet for the current user. No sudo, no Homebrew.
#   1. builds the app and copies it to ~/Applications
#   2. copies the hook to ~/.claude/hooks/
#   3. adds the hook to ~/.claude/settings.json (backed up first; your other hooks stay)
#   4. turns on launch at login and starts the pet
# Safe to re-run.
set -euo pipefail
cd "$(dirname "$0")"

for tool in xcrun jq /usr/bin/python3; do
  command -v "$tool" >/dev/null 2>&1 || { echo "error: '$tool' is missing (xcode-select --install)" >&2; exit 1; }
done

./build.sh

APP_DIR="$HOME/Applications"
APP="$APP_DIR/Session Pet.app"
HOOK="$HOME/.claude/hooks/session-pet-hook.py"
SETTINGS="$HOME/.claude/settings.json"

pkill -x SessionPet 2>/dev/null && sleep 0.5 || true
mkdir -p "$APP_DIR" "$HOME/.claude/hooks"
rm -rf "$APP"
cp -R "build/Session Pet.app" "$APP"
install -m 755 hooks/session-pet-hook.py "$HOOK"
echo "installed $APP"
echo "installed $HOOK"

[ -f "$SETTINGS" ] || echo '{}' > "$SETTINGS"
BACKUP="$SETTINGS.bak-session-pet-$(date +%Y%m%d-%H%M%S)"
cp "$SETTINGS" "$BACKUP"
echo "backed up settings -> $BACKUP"

CMD="/usr/bin/python3 \"$HOOK\""
TMP=$(mktemp)
jq --arg cmd "$CMD" '
  def mine: ((.command // "") | contains("session-pet-hook"));
  def add(ev; kind; matcher; secs):
    .hooks[ev] = (
      ((.hooks[ev] // []) | map(.hooks = ((.hooks // []) | map(select(mine | not))))
                          | map(select((.hooks | length) > 0)))
      + [ {hooks: [{type: "command", command: ($cmd + " " + kind), timeout: secs}]}
          + (if matcher == null then {} else {matcher: matcher} end) ]
    );
  def drop(ev):
    if .hooks[ev] then
      .hooks[ev] = ((.hooks[ev] | map(.hooks = ((.hooks // []) | map(select(mine | not)))))
                    | map(select((.hooks | length) > 0)))
      | if (.hooks[ev] | length) == 0 then del(.hooks[ev]) else . end
    else . end;
  .hooks = (.hooks // {})
  | add("Stop"; "done"; null; 10)
  | add("Notification"; "idle"; null; 10)
  | drop("SessionEnd")
  | add("PreToolUse"; "ask"; "AskUserQuestion|ExitPlanMode"; 10)
  | add("PermissionRequest"; "perm"; null; 120)
' "$SETTINGS" > "$TMP"
jq empty "$TMP"
mv "$TMP" "$SETTINGS"
echo "hooked into $SETTINGS (Stop, Notification, PreToolUse, PermissionRequest)"

AGENT="$HOME/Library/LaunchAgents/local.sessionpet.plist"
mkdir -p "$(dirname "$AGENT")"
cat > "$AGENT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>local.sessionpet</string>
  <key>ProgramArguments</key>
  <array><string>/usr/bin/open</string><string>-g</string><string>$APP</string></array>
  <key>RunAtLoad</key><true/>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
</dict>
</plist>
PLIST
echo "launch at login: on"

open -g "$APP"
echo
echo "Done. The pet is on the right edge of your screen."
echo "Right-click him for the menu (Test balonu fires a sample card). Ctrl+Opt+Cmd+P hides/shows him."
