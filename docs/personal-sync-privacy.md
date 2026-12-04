# Personal sync: what data goes where

The personal sync reads your private messages, so it is worth knowing
exactly where everything lives. Short version: **audio and the message
archives stay on your machine; the text Claude reads to do the sync is sent
to Claude; what it writes lands in your vault.**

## Stays on your machine

| What | Where (default) | Notes |
|---|---|---|
| WhatsApp message history | `~/mcp/whatsapp-mcp/whatsapp-bridge/store/messages.db` | Everything the bridge has received since it was linked, 1:1 and groups. |
| WhatsApp session keys | `.../store/whatsapp.db` | **Anyone with this file can act as a linked device on your account.** Treat it like a password. |
| WhatsApp media you opened | `.../store/<chat>/` | Voice notes and photos downloaded by `transcribe_voice`, `view_image` or `download_media`. |
| WhatsApp transcripts | `.../store/transcripts.json` | Cached so a voice note is transcribed once. |
| Telegram session | `~/mcp/telegram-mcp/.env` | A session string with **full access to your Telegram account**. Never commit or share it. |
| Telegram downloads and transcripts | under `~/mcp/telegram-mcp/` | |
| Voice-note audio | never leaves | Transcribed by faster-whisper on your CPU. The model (~500 MB) is cached under `~/.cache/huggingface/`. |
| Logs | `~/Library/Logs/` (macOS), `%LOCALAPPDATA%\SecondBrain\logs` (Windows) | The nightly log holds the end-of-run report, which can name people and plans. |

Keep `~/mcp` out of cloud-synced folders (iCloud Drive, OneDrive, Dropbox)
and out of any git repository.

## Sent to Claude

To do the sync, Claude reads messages, emails, calendar events, the
**transcripts** of voice notes and the **photos** it decides to look at.
That text and those images are sent to Anthropic as part of the conversation,
under the terms of the account you logged the personal instance in with.
Audio is never sent, only its transcript.

Gmail, Google Calendar and Notion are reached through claude.ai connectors
you authorise with OAuth; you can disconnect them at any time from
claude.ai's connector settings.

No other third party is involved by default. Telegram's `groq` transcription
engine **would** upload audio to Groq; the installers set the local `whisper`
engine instead, and `scripts/doctor.sh` warns if that changes.

## Written to your vault

Decisions, open threads, people notes, inbox notes and (optionally) the
Personal Brief. If the vault itself is synced (Obsidian Sync, iCloud,
OneDrive) or shared with others, so is what the sync writes. That is why
personal content goes to the `- Personal` files, which you can keep out of
anything you share, and why the Personal Brief is logistics only.

## What the sync is allowed to do

The nightly run loads `integrations/personal-sync/permissions.json`: it may
use the six servers it needs, and 127 tools are **denied**: everything that
sends, replies, reacts, forwards, deletes messages, marks as read, or changes
chats, labels and invites. Denied tools are removed from the run entirely. It
can still write to the vault, create and update calendar events and Notion
tasks, and delete Inbox notes it has merged. Interactive sessions you run
yourself are not restricted this way.

## Other people

Your contacts did not sign up for this. The sync skips group chats, is told
not to store chitchat or other people's private matters beyond what you need
for continuity, and writes facts, not interpretations of motive. Be
especially careful before sharing a vault that contains people notes.

## Removing everything

1. Stop the jobs: `launchctl bootout gui/$(id -u)/<label>` for the
   `personal-sync` and `whatsapp-bridge` agents and delete their plists in
   `~/Library/LaunchAgents/` (Windows: `Unregister-ScheduledTask` for
   "SecondBrain personal sync" and "SecondBrain WhatsApp bridge").
2. WhatsApp on your phone: Settings, Linked devices, log out the bridge.
3. Telegram: Settings, Devices, terminate the session.
4. Delete `~/mcp/whatsapp-mcp/whatsapp-bridge/store/`, `~/mcp/telegram-mcp/.env`
   and the logs.
5. Disconnect Gmail, Calendar and Notion in claude.ai's connector settings,
   then delete `~/.claude-personal`.
6. Optional: delete the whisper model from `~/.cache/huggingface/hub/`.
