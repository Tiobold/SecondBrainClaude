# Personal daily sync (unattended)

A second Claude Code instance, logged in with your **personal** account, that
runs every evening with nobody watching. It reads WhatsApp and Telegram 1:1
chats, personal Gmail and Google Calendar, and writes what matters into the
vault (decisions, open threads, people notes) and new to-dos into Notion. It
never sends anything.

Kept separate from the work instance on purpose: own `CLAUDE_CONFIG_DIR`, own
login, own MCP servers, so work and personal data stay apart.

What it reads, what reaches Claude and how to wipe it all:
[`docs/personal-sync-privacy.md`](../../docs/personal-sync-privacy.md).

## Install

```bash
./scripts/setup-personal-sync.sh ~/ObsidianVaults/SecondBrain
# or as part of the full setup:
./scripts/setup-all.sh ~/ObsidianVaults/SecondBrain --personal-sync
```

On **Windows** (PowerShell; uses winget and Task Scheduler):

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\setup-personal-sync.ps1 "$env:USERPROFILE\ObsidianVaults\SecondBrain"
```

Options: `--name`, `--email`, `--api-key`, `--mcp-dir` (default `~/mcp`),
`--time HH:MM` (default 20:04), `--skip-whatsapp`, `--skip-telegram`; on
Windows the same as `-Name`, `-Email`, `-ApiKey`, `-McpDir`, `-Time`,
`-SkipWhatsApp`, `-SkipTelegram`. Safe to re-run. It also drops a starter
`Meta/Claude Context/Daily Sync Instructions - Personal.md` into the vault
(from `templates/claude-context/`) unless you already have one, plus
`Open Threads - Personal.md`, `Decisions Log - Personal.md` and
`Personal Brief.md`, so personal content never lands in the shared work files.

To run the same sync by hand, ask Claude to "run my personal sync" (the
`personal-sync` skill). To check everything is healthy: `scripts/doctor.sh`.

## Pieces

| File | Role |
|---|---|
| `prompt.md` | The headless prompt. Short: the real procedure lives in the vault note `Meta/Claude Context/Daily Sync Instructions - Personal.md`, so you can change behaviour without touching the machine. |
| `run.sh` | What launchd runs: `claude -p "$(cat prompt.md)"`, logging to `~/Library/Logs/personal-sync.log`. |
| `permissions.json` | Allow and deny rules for the nightly run (see below). |
| `setup.sh` | Installs Claude Code, registers the MCP servers, pre-approves them for headless use, schedules the nightly run. |
| `run.ps1`, `run-bridge.ps1` | Windows: the nightly run, and a loop that keeps the WhatsApp bridge running (both started by Task Scheduler). Logs in `%LOCALAPPDATA%\SecondBrain\logs`. |

Media support (contact names, local voice-note transcription, images) comes
from [`../whatsapp-mcp`](../whatsapp-mcp/README.md) and
[`../telegram-mcp`](../telegram-mcp/README.md).

## Windows notes

- The WhatsApp bridge uses go-sqlite3, which needs **cgo and a C compiler**.
  The installer adds WinLibs (gcc) through winget and builds with
  `CGO_ENABLED=1`; if the build fails, install
  [MSYS2](https://www.msys2.org/) and put its `ucrt64\bin` on `PATH`.
- whatsapp-mcp is cloned with `core.autocrlf=false` so the patch (LF line
  endings) applies.
- The first WhatsApp link opens the bridge in its own window for the QR code;
  close it once it says *Connected*. After that a hidden logon task keeps it
  running.
- Both scheduled tasks run as you, so they only run while you are logged in.
  The nightly one catches up at next login if the PC was off.

## Things that bit in practice

- **Pre-approve every server, then deny the dangerous tools.** A headless run
  has nobody to click "allow": any MCP server not pre-approved is silently
  refused, so Gmail, Calendar and Notion would quietly drop out. But allowing
  a whole server also allows its send and delete tools. `permissions.json`
  does both: it allows the six servers and denies 127 tools that send, reply,
  react, forward, delete messages, mark as read, or change chats, labels and
  invites. Deny wins over allow, and denied tools are removed from the run
  entirely, so the model never sees them. `run.sh` passes it with
  `--settings`, so it applies only to the nightly run; interactive sessions
  with the same account can still send when you ask. Telegram's part is
  every tool not annotated `readOnlyHint`, minus `download_media` and the two
  read-only export tools; regenerate it when telegram-mcp adds tools.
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
