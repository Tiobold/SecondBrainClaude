#!/usr/bin/env bash
# Health check for the personal sync (macOS). Read-only: it changes nothing.
# The WhatsApp bridge in particular fails quietly (reads keep working from the
# local copy), so run this when the sync output looks thin.
#
# Usage: ./scripts/doctor.sh [--mcp-dir DIR] [--quick]
#   --quick   skip `claude mcp list`, which starts every server (~30 s)
# Exit code: 0 all OK, 1 warnings only, 2 something failed.

set -uo pipefail
MCP_DIR="$HOME/mcp"; QUICK=0
while [ $# -gt 0 ]; do
  case "$1" in
    --mcp-dir) MCP_DIR="$2"; shift 2 ;;
    --quick) QUICK=1; shift ;;
    *) echo "Unknown argument: $1" >&2; exit 2 ;;
  esac
done
export CLAUDE_CONFIG_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude-personal}"
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
[ -f "$CLAUDE_CONFIG_DIR/obsidian.crt" ] && export NODE_EXTRA_CA_CERTS="$CLAUDE_CONFIG_DIR/obsidian.crt"
SYNC_DIR="$MCP_DIR/personal-sync"; WA="$MCP_DIR/whatsapp-mcp"; TG="$MCP_DIR/telegram-mcp"
WARN=0; FAIL=0
ok()   { printf '  \033[32mOK\033[0m    %s\n' "$*"; }
warn() { printf '  \033[33mWARN\033[0m  %s\n' "$*"; WARN=$((WARN+1)); }
fail() { printf '  \033[31mFAIL\033[0m  %s\n' "$*"; FAIL=$((FAIL+1)); }
section() { printf '\n%s\n' "$*"; }

# launchd job whose label contains $1: prints "label<TAB>plist path"
find_job() {
  local p
  for p in "$HOME"/Library/LaunchAgents/*"$1"*.plist; do
    [ -f "$p" ] || continue
    printf '%s\t%s\n' "$(plutil -extract Label raw "$p" 2>/dev/null)" "$p"; return 0
  done
  return 1
}
job_loaded() { launchctl print "gui/$(id -u)/$1" >/dev/null 2>&1; }
log_of() { plutil -extract StandardOutPath raw "$1" 2>/dev/null; }
age_hours() { echo $(( ( $(date +%s) - $1 ) / 3600 )); }

section "Claude Code"
if command -v claude >/dev/null; then ok "claude $(claude --version 2>/dev/null | head -1)"; else fail "claude not on PATH"; fi
[ -d "$CLAUDE_CONFIG_DIR" ] && ok "personal config: $CLAUDE_CONFIG_DIR" || fail "no personal config dir at $CLAUDE_CONFIG_DIR"
if [ "$QUICK" -eq 0 ] && command -v claude >/dev/null; then
  MCP_LIST="$(claude mcp list 2>/dev/null)"
  for srv in obsidian whatsapp telegram-mcp "claude.ai Gmail" "claude.ai Google Calendar" "claude.ai Notion"; do
    line="$(grep -F "$srv:" <<<"$MCP_LIST" | head -1)"
    case "$line" in
      "") case "$srv" in claude.ai*) warn "$srv not connected to the personal account (connect it in /mcp)" ;; *) fail "server $srv not registered" ;; esac ;;
      *Connected*) ok "$srv connected" ;;
      *[Aa]uthenticat*) warn "$srv needs authentication (run /mcp in a personal session)" ;;
      *) fail "$srv failed to start: ${line#*: }" ;;
    esac
  done
fi

section "Nightly sync"
if JOB="$(find_job personal-sync)"; then
  LABEL="${JOB%%$'\t'*}"; PLIST="${JOB#*$'\t'}"
  job_loaded "$LABEL" && ok "scheduled ($LABEL)" || fail "$LABEL is installed but not loaded: launchctl bootstrap gui/$(id -u) $PLIST"
  LOG="$(log_of "$PLIST")"
  if [ -n "$LOG" ] && [ -s "$LOG" ]; then
    last_start="$(grep -E '^=== [0-9]{4}-' "$LOG" | tail -1 | sed 's/^=== //')"
    last_exit="$(grep -E '^=== exit ' "$LOG" | tail -1 | awk '{print $3}')"
    if [ -n "$last_start" ]; then
      ts="$(date -j -f '%Y-%m-%d %H:%M:%S' "$last_start" +%s 2>/dev/null || echo 0)"
      h="$(age_hours "$ts")"
      [ "$h" -le 26 ] && ok "last run $last_start (${h}h ago)" || warn "last run $last_start, ${h}h ago (expected daily)"
      [ "${last_exit:-1}" = "0" ] && ok "last run exited 0" || fail "last run exited ${last_exit:-?}; see $LOG"
    else warn "no completed run in $LOG yet"; fi
  else warn "no log yet (has it run? log: ${LOG:-unknown})"; fi
else fail "no personal-sync launchd job in ~/Library/LaunchAgents"; fi
if [ -f "$SYNC_DIR/permissions.json" ] && grep -q -- '--settings permissions.json' "$SYNC_DIR/run.sh" 2>/dev/null; then
  n="$(python3 -c "import json;print(len(json.load(open('$SYNC_DIR/permissions.json'))['permissions']['deny']))" 2>/dev/null)"
  ok "send/delete tools blocked for the nightly run (${n:-?} deny rules)"
else
  warn "run.sh does not pass permissions.json: the nightly run can use send and delete tools"
fi
[ -f "$SYNC_DIR/prompt.md" ] && ok "prompt: $SYNC_DIR/prompt.md" || fail "missing $SYNC_DIR/prompt.md"

section "WhatsApp"
if [ -d "$WA" ]; then
  if JOB="$(find_job whatsapp-bridge)"; then
    LABEL="${JOB%%$'\t'*}"; PLIST="${JOB#*$'\t'}"
    job_loaded "$LABEL" && ok "bridge job loaded ($LABEL)" || fail "bridge job $LABEL not loaded"
    BLOG="$(log_of "$PLIST")"
  else warn "no whatsapp-bridge launchd job; the bridge only runs while started by hand"; BLOG=""; fi
  if curl -s -o /dev/null -m 3 "http://localhost:8080/api/send" 2>/dev/null || lsof -nP -iTCP:8080 -sTCP:LISTEN >/dev/null 2>&1; then
    ok "bridge API listening on :8080"
  else fail "bridge API not reachable on :8080 (sending and media download will fail)"; fi
  if [ -n "$BLOG" ] && [ -f "$BLOG" ]; then
    # Whichever event is most recent in the log is the current state.
    lastline() { grep -n -E "$1" "$BLOG" | tail -1 | cut -d: -f1; }
    l_ok="$(lastline 'Connected to WhatsApp')"; l_405="$(lastline 'Client outdated \(405\)')"
    l_qr="$(lastline '[Ss]can.*QR|QR code')"; l_out="$(lastline 'Logged out|logged out')"
    best=0; state=unknown
    for pair in "${l_ok:-0}:ok" "${l_405:-0}:405" "${l_qr:-0}:qr" "${l_out:-0}:out"; do
      n="${pair%%:*}"; [ "$n" -gt "$best" ] && { best="$n"; state="${pair#*:}"; }
    done
    case "$state" in
      ok)  ok "bridge logged in (latest log event: connected)" ;;
      405) fail "bridge says Client outdated (405): update whatsmeow and rebuild" ;;
      qr)  fail "bridge is waiting for a QR scan: tail -f $BLOG and re-link" ;;
      out) fail "bridge was logged out: re-link with a QR scan" ;;
      *)   warn "can't tell login state from $BLOG" ;;
    esac
  fi
  DB="$WA/whatsapp-bridge/store/messages.db"
  if [ -f "$DB" ]; then
    newest="$(python3 - "$DB" <<'PY' 2>/dev/null
import sqlite3,sys
from datetime import datetime
c=sqlite3.connect(f"file:{sys.argv[1]}?mode=ro",uri=True)
t=c.execute("select max(timestamp) from messages").fetchone()[0]
print(int(datetime.fromisoformat(str(t)).timestamp()) if t else 0)
PY
)"
    if [ -n "$newest" ] && [ "$newest" -gt 0 ]; then
      h="$(age_hours "$newest")"
      [ "$h" -le 24 ] && ok "newest stored message ${h}h old" || warn "newest stored message is ${h}h old: history may have stopped (bridge down or unlinked)"
    else warn "message store is empty"; fi
  else fail "no message store at $DB (bridge never linked)"; fi
else warn "WhatsApp not installed at $WA (skipped)"; fi

section "Telegram"
if [ -d "$TG" ]; then
  if [ -f "$TG/.env" ] && grep -qE '^TELEGRAM_(SESSION_STRING|SESSION_NAME)[A-Z_]*=.+' "$TG/.env"; then ok "session configured in $TG/.env"
  else fail "no Telegram session: cd $TG && uv run session_string_generator.py"; fi
  grep -q "TELEGRAM_TRANSCRIBE_ENGINE=whisper\|\"TELEGRAM_TRANSCRIBE_ENGINE\": \"whisper\"" "$CLAUDE_CONFIG_DIR/.claude.json" "$HOME/.claude-personal/.claude.json" 2>/dev/null \
    && ok "voice notes transcribed locally (whisper)" || warn "Telegram transcription not set to local whisper (audio may go to a third party)"
else warn "Telegram not installed at $TG (skipped)"; fi

section "Local transcription"
HF="${HF_HOME:-$HOME/.cache/huggingface}/hub"
ls -d "$HF"/models--Systran--faster-whisper-* >/dev/null 2>&1 && ok "whisper model cached ($(ls -d "$HF"/models--Systran--faster-whisper-* | sed 's/.*faster-whisper-//' | tr '\n' ' '))" \
  || warn "no whisper model cached yet; the first voice note downloads it (~500 MB)"

echo
if [ "$FAIL" -gt 0 ]; then echo "$FAIL failed, $WARN warnings"; exit 2
elif [ "$WARN" -gt 0 ]; then echo "All essentials OK, $WARN warnings"; exit 1
else echo "All OK"; fi
