#!/usr/bin/env bash
# Optional add-on: a separate, personal Claude Code instance that runs a
# nightly unattended sync of WhatsApp, Telegram, personal Gmail and Calendar
# into the vault, with voice notes transcribed and photos read locally.
# See integrations/personal-sync/README.md for what it does and why.
#
# macOS only (launchd). Safe to re-run: every step checks what is already done.
#
# Usage:
#   ./scripts/setup-personal-sync.sh /path/to/vault [options]
#
# Options:
#   --name NAME        Your name, for the sync prompt (asked if omitted)
#   --email EMAIL      Personal Gmail/Calendar address (asked if omitted)
#   --api-key KEY      Obsidian Local REST API key (auto-detected from the vault)
#   --mcp-dir DIR      Where to clone the MCP servers (default ~/mcp)
#   --time HH:MM       Nightly run time (default 20:04)
#   --skip-whatsapp    Don't set up WhatsApp
#   --skip-telegram    Don't set up Telegram

set -uo pipefail

VAULT_PATH="${1:?Usage: setup-personal-sync.sh /path/to/vault [--name N] [--email E] [--api-key KEY] [--mcp-dir DIR] [--time HH:MM] [--skip-whatsapp] [--skip-telegram]}"
shift || true

NAME="" ; EMAIL="" ; API_KEY="" ; MCP_DIR="$HOME/mcp" ; SYNC_TIME="20:04"
DO_WA=1 ; DO_TG=1
while [ $# -gt 0 ]; do
  case "$1" in
    --name) NAME="$2"; shift 2 ;;
    --email) EMAIL="$2"; shift 2 ;;
    --api-key) API_KEY="$2"; shift 2 ;;
    --mcp-dir) MCP_DIR="$2"; shift 2 ;;
    --time) SYNC_TIME="$2"; shift 2 ;;
    --skip-whatsapp) DO_WA=0; shift ;;
    --skip-telegram) DO_TG=0; shift ;;
    *) echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
done

[ "$(uname)" = "Darwin" ] || { echo "The personal sync uses launchd, so it is macOS only." >&2; exit 1; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
VAULT_PATH_ABS="$(cd "$VAULT_PATH" && pwd)" || { echo "Vault not found: $VAULT_PATH" >&2; exit 1; }
SYNC_DIR="$MCP_DIR/personal-sync"
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
mkdir -p "$MCP_DIR" "$HOME/Library/Logs"

STATUS_DEPS="skipped"; STATUS_WA="skipped"; STATUS_TG="skipped"
STATUS_NOTE="skipped"; STATUS_SYNC="skipped"
MANUAL=()

ask() {  # ask VAR "Prompt"
  local __v="$1" __p="$2" __a=""
  if [ -t 0 ]; then read -r -p "$__p" __a; fi
  printf -v "$__v" '%s' "$__a"
}

# --- 1. Tools -------------------------------------------------------------
echo "== 1/6: tools (git, uv, go, ffmpeg, claude) =="
need_brew=()
command -v git >/dev/null || need_brew+=(git)
command -v uv >/dev/null || need_brew+=(uv)
[ "$DO_WA" -eq 1 ] && ! command -v go >/dev/null && need_brew+=(go)
command -v ffmpeg >/dev/null || need_brew+=(ffmpeg)
if [ ${#need_brew[@]} -gt 0 ]; then
  if command -v brew >/dev/null; then
    echo "installing with Homebrew: ${need_brew[*]}"
    brew install "${need_brew[@]}"
  else
    echo "missing: ${need_brew[*]} and no Homebrew; install them and re-run" >&2
    exit 1
  fi
fi
command -v claude >/dev/null || curl -fsSL https://claude.ai/install.sh | bash
command -v claude >/dev/null && STATUS_DEPS="ok" || { echo "claude not on PATH; open a new Terminal and re-run" >&2; exit 1; }

# --- 2. WhatsApp ----------------------------------------------------------
if [ "$DO_WA" -eq 1 ]; then
  echo ""
  echo "== 2/6: WhatsApp MCP (names, local voice transcription, images) =="
  WA="$MCP_DIR/whatsapp-mcp"
  PATCH="$REPO_DIR/integrations/whatsapp-mcp/whatsapp-mcp-local.patch"
  [ -d "$WA/.git" ] || git clone -q https://github.com/lharries/whatsapp-mcp.git "$WA"
  if git -C "$WA" apply --reverse --check "$PATCH" 2>/dev/null; then
    echo "patch already applied"
  elif git -C "$WA" apply --check "$PATCH" 2>/dev/null; then
    git -C "$WA" apply "$PATCH" && echo "patch applied"
  else
    echo "patch does not apply to $WA (local changes or a newer upstream);" >&2
    echo "see integrations/whatsapp-mcp/README.md to apply it by hand" >&2
  fi
  if (cd "$WA/whatsapp-bridge" && go mod tidy && go build -o whatsapp-bridge .) \
     && (cd "$WA/whatsapp-mcp-server" && uv sync -q); then
    LABEL_WA="com.${USER}.whatsapp-bridge"
    PL="$HOME/Library/LaunchAgents/$LABEL_WA.plist"
    cat > "$PL" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL_WA</string>
  <key>ProgramArguments</key><array><string>$WA/whatsapp-bridge/whatsapp-bridge</string></array>
  <key>WorkingDirectory</key><string>$WA/whatsapp-bridge</string>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>60</integer>
  <key>StandardOutPath</key><string>$HOME/Library/Logs/whatsapp-bridge.log</string>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/whatsapp-bridge.log</string>
</dict></plist>
PLIST
    launchctl bootout "gui/$(id -u)/$LABEL_WA" 2>/dev/null
    launchctl bootstrap "gui/$(id -u)" "$PL"
    STATUS_WA="ok (bridge runs as $LABEL_WA)"
    if [ ! -s "$WA/whatsapp-bridge/store/whatsapp.db" ] || ! grep -q "Connected to WhatsApp" "$HOME/Library/Logs/whatsapp-bridge.log" 2>/dev/null; then
      MANUAL+=("Link WhatsApp: run  tail -f ~/Library/Logs/whatsapp-bridge.log  and scan the QR code with WhatsApp > Linked devices (re-link about every 20 days).")
    fi
  else
    STATUS_WA="failed - see output above"
  fi
fi

# --- 3. Telegram ----------------------------------------------------------
if [ "$DO_TG" -eq 1 ]; then
  echo ""
  echo "== 3/6: Telegram MCP (local whisper) =="
  TG="$MCP_DIR/telegram-mcp"
  [ -d "$TG/.git" ] || git clone -q https://github.com/chigwell/telegram-mcp.git "$TG"
  if (cd "$TG" && uv sync -q --extra whisper --inexact); then
    STATUS_TG="ok"
    if [ ! -f "$TG/.env" ]; then
      login=""; ask login "Log in to Telegram now (needs API ID/hash from my.telegram.org)? [y/N] "
      if [ "$login" = "y" ] || [ "$login" = "Y" ]; then
        (cd "$TG" && uv run session_string_generator.py) || true
      fi
      [ -f "$TG/.env" ] || MANUAL+=("Log in to Telegram: cd $TG && uv run session_string_generator.py  (API ID and hash from https://my.telegram.org).")
    fi
  else
    STATUS_TG="failed - see output above"
  fi
fi

# --- 4. Vault note --------------------------------------------------------
echo ""
echo "== 4/6: sync instructions and personal context notes in the vault =="
NOTE="$VAULT_PATH_ABS/Meta/Claude Context/Daily Sync Instructions - Personal.md"
if [ -f "$NOTE" ]; then
  STATUS_NOTE="kept existing note"
else
  mkdir -p "$(dirname "$NOTE")"
  cp "$REPO_DIR/templates/claude-context/daily-sync-instructions-personal.md" "$NOTE"
  STATUS_NOTE="created (edit it to taste)"
fi
echo "$STATUS_NOTE: $NOTE"
for pair in "open-threads-personal.md:Open Threads - Personal.md" \
            "decisions-log-personal.md:Decisions Log - Personal.md" \
            "personal-brief.md:Personal Brief.md"; do
  src="$REPO_DIR/templates/claude-context/${pair%%:*}"
  dest="$VAULT_PATH_ABS/Meta/Claude Context/${pair#*:}"
  if [ -f "$dest" ]; then echo "kept existing $dest"; else cp "$src" "$dest" && echo "created $dest"; fi
done

# --- 5. Sync folder, prompt -------------------------------------------------
echo ""
echo "== 5/6: personal sync folder =="
mkdir -p "$SYNC_DIR"
cp "$REPO_DIR/integrations/personal-sync/run.sh" "$REPO_DIR/integrations/personal-sync/setup.sh" \
   "$REPO_DIR/integrations/personal-sync/permissions.json" "$SYNC_DIR/"
if [ ! -f "$SYNC_DIR/prompt.md" ]; then
  [ -n "$NAME" ] || ask NAME "Your name (for the sync prompt): "
  [ -n "$EMAIL" ] || ask EMAIL "Personal Gmail address: "
  NAME="${NAME:-the user}"; EMAIL="${EMAIL:-the personal account}"
  python3 - "$REPO_DIR/integrations/personal-sync/prompt.md" "$SYNC_DIR/prompt.md" "$NAME" "$EMAIL" <<'PY'
import sys
src, dst, name, email = sys.argv[1:]
t = open(src).read().replace("<NAME>", name).replace("<PERSONAL_EMAIL>", email)
open(dst, "w").write(t)
PY
  echo "wrote $SYNC_DIR/prompt.md"
else
  echo "kept existing $SYNC_DIR/prompt.md"
fi

# --- 6. Register servers, permissions, schedule -----------------------------
echo ""
echo "== 6/6: personal Claude Code instance + nightly schedule =="
if [ -z "$API_KEY" ]; then
  DATA_JSON="$VAULT_PATH_ABS/.obsidian/plugins/obsidian-local-rest-api/data.json"
  [ -f "$DATA_JSON" ] && API_KEY="$(python3 -c "
import json
d = json.load(open('$DATA_JSON'))
print(next((d[k] for k in ('apiKey','api_key','apiToken') if d.get(k)), ''))" 2>/dev/null || true)"
fi
if [ -z "$API_KEY" ] && [ -z "${OBSIDIAN_MCP_URL:-}" ]; then
  echo "no Obsidian API key found; open the vault in Obsidian once and re-run, or pass --api-key" >&2
  STATUS_SYNC="failed - no Obsidian API key"
else
  HH="${SYNC_TIME%%:*}"; MM="${SYNC_TIME##*:}"
  if OBSIDIAN_API_KEY="$API_KEY" MCP_DIR="$MCP_DIR" SYNC_HOUR="$((10#$HH))" SYNC_MINUTE="$((10#$MM))" \
       DO_WHATSAPP="$DO_WA" DO_TELEGRAM="$DO_TG" bash "$SYNC_DIR/setup.sh"; then
    STATUS_SYNC="ok (daily at $SYNC_TIME)"
    MANUAL+=("Log in the personal instance: CLAUDE_CONFIG_DIR=~/.claude-personal claude, then /login with your PERSONAL account.")
    MANUAL+=("In that session, connect Gmail, Google Calendar and Notion (claude.ai connectors) via /mcp, and check every server shows as connected.")
  else
    STATUS_SYNC="failed - see output above"
  fi
fi

cat <<EOF

============================================================
Personal sync setup summary
============================================================
Tools:                  $STATUS_DEPS
WhatsApp:               $STATUS_WA
Telegram:               $STATUS_TG
Vault instructions:     $STATUS_NOTE
Personal sync:          $STATUS_SYNC

Left for you (nothing can script these):
EOF
i=1; for m in ${MANUAL[@]+"${MANUAL[@]}"}; do echo "  $i. $m"; i=$((i+1)); done
cat <<EOF
  $i. Run it once by hand to check: bash $SYNC_DIR/run.sh ; the nightly log is
     ~/Library/Logs/personal-sync.log
============================================================
EOF
