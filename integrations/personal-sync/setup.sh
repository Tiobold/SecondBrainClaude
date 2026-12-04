#!/bin/bash
# Personal Claude Code instance: its own account and config dir, local MCP
# servers for WhatsApp and Telegram, and a nightly unattended sync via launchd.
#
# Usually called by scripts/setup-personal-sync.sh. To run it on its own:
#   1. Copy this folder to ~/mcp/personal-sync and fill in prompt.md placeholders.
#   2. export OBSIDIAN_API_KEY=...   (Local REST API key; uses obsidian-mcp-server)
#      or OBSIDIAN_MCP_URL=... OBSIDIAN_AUTH_HEADER="Bearer ..." (an HTTP MCP endpoint)
#   3. bash ~/mcp/personal-sync/setup.sh
# Optional: MCP_DIR (default ~/mcp), DO_WHATSAPP=0, DO_TELEGRAM=0, SYNC_HOUR, SYNC_MINUTE.
set -uo pipefail
export CLAUDE_CONFIG_DIR="$HOME/.claude-personal"
export PATH="$HOME/.local/bin:/opt/homebrew/bin:$PATH"
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MCP_DIR="${MCP_DIR:-$HOME/mcp}"
DO_WHATSAPP="${DO_WHATSAPP:-1}"; DO_TELEGRAM="${DO_TELEGRAM:-1}"
LABEL="com.${USER}.personal-sync"
SYNC_HOUR="${SYNC_HOUR:-20}"; SYNC_MINUTE="${SYNC_MINUTE:-4}"
mkdir -p "$CLAUDE_CONFIG_DIR" "$HOME/Library/Logs"
chmod +x "$DIR/run.sh"

echo "== 1. Claude Code"
command -v claude >/dev/null || curl -fsSL https://claude.ai/install.sh | bash
claude --version || { echo "claude not on PATH; open a new Terminal and re-run"; exit 1; }

echo "== 2. MCP servers for the personal instance"
for s in obsidian whatsapp telegram-mcp; do claude mcp remove -s user "$s" >/dev/null 2>&1; done
if [ -n "${OBSIDIAN_MCP_URL:-}" ]; then
  claude mcp add -s user --transport http obsidian "$OBSIDIAN_MCP_URL" --header "Authorization: ${OBSIDIAN_AUTH_HEADER:?set OBSIDIAN_AUTH_HEADER}"
else
  claude mcp add -s user obsidian -e MCP_TRANSPORT_TYPE=stdio -e "OBSIDIAN_API_KEY=${OBSIDIAN_API_KEY:?set OBSIDIAN_API_KEY or OBSIDIAN_MCP_URL}" \
    -e OBSIDIAN_BASE_URL=https://127.0.0.1:27124 -e OBSIDIAN_VERIFY_SSL=false -- npx -y obsidian-mcp-server@latest
fi
[ "$DO_WHATSAPP" = 1 ] && claude mcp add -s user whatsapp -- "$(command -v uv)" --directory "$MCP_DIR/whatsapp-mcp/whatsapp-mcp-server" run main.py
# Server name before the -e flags: -e is variadic.
[ "$DO_TELEGRAM" = 1 ] && claude mcp add -s user telegram-mcp -e TELEGRAM_SESSION_LOCK=shared -e TELEGRAM_TRANSCRIBE_ENGINE=whisper \
  -- "$(command -v uv)" --directory "$MCP_DIR/telegram-mcp" run main.py

echo "== 3. Pre-approve the servers for headless runs"
# Without these the unattended run cannot call them: there is nobody to approve.
# Gmail, Calendar and Notion are claude.ai connectors; connect them once in an
# interactive session (/mcp) with the personal account.
/usr/bin/python3 - "$CLAUDE_CONFIG_DIR/settings.json" <<'PY'
import json,sys,os
p=sys.argv[1]
s=json.load(open(p)) if os.path.exists(p) else {}
allow=s.setdefault("permissions",{}).setdefault("allow",[])
for r in ("mcp__obsidian","mcp__whatsapp","mcp__telegram-mcp",
          "mcp__claude_ai_Gmail","mcp__claude_ai_Google_Calendar","mcp__claude_ai_Notion"):
    r in allow or allow.append(r)
json.dump(s,open(p,"w"),indent=2); print("allow:",allow)
PY

echo "== 4. Nightly run at ${SYNC_HOUR}:$(printf %02d "$SYNC_MINUTE")"
PL="$HOME/Library/LaunchAgents/$LABEL.plist"
cat > "$PL" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>/bin/zsh</string><string>$DIR/run.sh</string></array>
  <key>StartCalendarInterval</key><dict><key>Hour</key><integer>$SYNC_HOUR</integer><key>Minute</key><integer>$SYNC_MINUTE</integer></dict>
  <key>StandardOutPath</key><string>$HOME/Library/Logs/personal-sync.log</string>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/personal-sync.log</string>
</dict></plist>
PLIST
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
launchctl bootstrap "gui/$(id -u)" "$PL" && echo "scheduled daily"

echo
echo "Next: CLAUDE_CONFIG_DIR=~/.claude-personal claude"
echo "  /login with your personal account, then /mcp to check every server."
