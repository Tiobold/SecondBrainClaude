#!/bin/zsh
# Personal daily sync, run headless by launchd (see setup.sh).
export CLAUDE_CONFIG_DIR="$HOME/.claude-personal"
# Only needed if the Obsidian Local REST API uses a self-signed certificate:
[ -f "$HOME/.claude-personal/obsidian.crt" ] && export NODE_EXTRA_CA_CERTS="$HOME/.claude-personal/obsidian.crt"
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
cd "${0:A:h}" || exit 1
echo "=== $(date '+%Y-%m-%d %H:%M:%S')"
# permissions.json blocks every send/reply/delete tool for this run only;
# interactive sessions with the same account are unaffected.
claude -p "$(cat prompt.md)" --settings permissions.json --output-format text
echo "=== exit $?"
