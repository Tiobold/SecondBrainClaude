# Personal daily sync (unattended)

A second Claude Code instance, logged in with your **personal** account, that
runs every evening with nobody watching. It reads WhatsApp and Telegram 1:1
chats, personal Gmail and Google Calendar, and writes what matters into the
vault (decisions, open threads, people notes) and new to-dos into Notion. It
never sends anything.

Kept separate from the work instance on purpose: own `CLAUDE_CONFIG_DIR`, own
login, own MCP servers, so work and personal data stay apart.

## Install

```bash
./scripts/setup-personal-sync.sh ~/ObsidianVaults/SecondBrain
# or as part of the full setup:
./scripts/setup-all.sh ~/ObsidianVaults/SecondBrain --personal-sync
```

Options: `--name`, `--email`, `--api-key`, `--mcp-dir` (default `~/mcp`),
`--time HH:MM` (default 20:04), `--skip-whatsapp`, `--skip-telegram`. Safe to
re-run. It also drops a starter
`Meta/Claude Context/Daily Sync Instructions - Personal.md` into the vault
(from `templates/claude-context/`) unless you already have one.

## Pieces

| File | Role |
|---|---|
| `prompt.md` | The headless prompt. Short: the real procedure lives in the vault note `Meta/Claude Context/Daily Sync Instructions - Personal.md`, so you can change behaviour without touching the machine. |
| `run.sh` | What launchd runs: `claude -p "$(cat prompt.md)"`, logging to `~/Library/Logs/personal-sync.log`. |
| `setup.sh` | Installs Claude Code, registers the MCP servers, pre-approves them for headless use, schedules the nightly run. |

Media support (contact names, local voice-note transcription, images) comes
from [`../whatsapp-mcp`](../whatsapp-mcp/README.md) and
[`../telegram-mcp`](../telegram-mcp/README.md).

## Things that bit in practice

- **Pre-approve every server.** A headless run has nobody to click "allow": any
  MCP server missing from `permissions.allow` is silently refused, so Gmail,
  Calendar and Notion would quietly drop out. `setup.sh` allows all six.
  Allowing a whole server also allows its send and delete tools; the prompt's
  "never send" rule is what holds the sync to read-only.
- **The WhatsApp bridge dies quietly.** Reads keep working from the local
  SQLite copy even when the bridge is down, so the sync looks fine while
  history has stopped. Check `~/Library/Logs/whatsapp-bridge.log` for
  `Client outdated (405)` (update whatsmeow) or a QR prompt (re-link, roughly
  every 20 days).
- **Big vault notes.** Some context files outgrow a single MCP read. Read them
  by heading (`vault_read` with `targetType: heading`) rather than whole.
- **Edit by heading, not by block index.** `vault_patch` with `within` counts
  blocks in a way that is easy to get wrong; replacing a whole heading's
  content is safer. If something does get clobbered, Obsidian's core *File
  recovery* plugin keeps snapshots you can restore from.
