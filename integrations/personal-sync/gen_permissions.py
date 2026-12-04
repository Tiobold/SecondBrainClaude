#!/usr/bin/env python3
"""Build permissions.json for the unattended personal sync.

allow: the six servers the sync uses (a headless run cannot ask for approval).
deny:  every tool that sends, replies, reacts, deletes, marks as read or
       changes chats/labels/invites. Deny wins over allow, and Claude Code
       removes denied tools from the run, so the model never sees them.

Telegram's list is derived from telegram-mcp's own annotations: every tool not
marked readOnlyHint=True is denied, except the few the sync needs.

Usage:
  gen_permissions.py TELEGRAM_MCP_DIR [OUT]      write OUT (default: permissions.json next to this file)
  gen_permissions.py TELEGRAM_MCP_DIR --check    exit 1 if a Telegram write tool is not denied
"""
import glob
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))

ALLOW = [
    "mcp__obsidian", "mcp__whatsapp", "mcp__telegram-mcp",
    "mcp__claude_ai_Gmail", "mcp__claude_ai_Google_Calendar", "mcp__claude_ai_Notion",
]
# Telegram tools that are not annotated read-only but only read or save locally.
TELEGRAM_KEEP = {"download_media", "export_chat_history", "export_unread_messages"}
WHATSAPP_DENY = ["send_message", "send_file", "send_audio_message"]
GMAIL_DENY = (
    "send_message reply forward create_draft update_draft delete_draft create_label update_label "
    "delete_label label_message label_thread unlabel_message unlabel_thread update_message_labels "
    "trash_message trash_thread untrash_message untrash_thread mark_message_spam mark_thread_spam "
    "unmark_message_spam unmark_thread_spam apply_sensitive_message_label apply_sensitive_thread_label"
).split()
# Creating and updating events is part of the sync; deleting and RSVPing is not.
CALENDAR_DENY = ["delete_event", "respond_to_event"]
# Creating and updating pages (tasks, the Outbox) is part of the sync.
NOTION_DENY = (
    "notion-delete-pages notion-delete-databases notion-create-comment notion-delete-comment "
    "notion-update-comment notion-set-comment-reaction notion-set-discussion-resolved "
    "notion-calendar-create-events notion-calendar-update-events notion-calendar-cancel-events "
    "notion-spawn-session notion-send-message-to-session notion-stop-session"
).split()
# Note deletion stays allowed: the sync removes Inbox notes once merged.
OBSIDIAN_DENY = ["command_execute"]


def telegram_write_tools(tg_dir):
    tools = set()
    for path in glob.glob(os.path.join(tg_dir, "telegram_mcp", "tools", "*.py")):
        src = open(path, encoding="utf-8").read()
        for m in re.finditer(r"@mcp\.tool\((.*?)\)\s*\n(?:@[^\n]*\n)*async def (\w+)", src, re.S):
            if "readOnlyHint=True" not in m.group(1):
                tools.add(m.group(2))
    if not tools:
        sys.exit(f"no tools found under {tg_dir}/telegram_mcp/tools: wrong directory?")
    return sorted(tools - TELEGRAM_KEEP)


def build(tg_dir):
    deny = (
        [f"mcp__whatsapp__{t}" for t in WHATSAPP_DENY]
        + [f"mcp__telegram-mcp__{t}" for t in telegram_write_tools(tg_dir)]
        + [f"mcp__claude_ai_Gmail__{t}" for t in GMAIL_DENY]
        + [f"mcp__claude_ai_Google_Calendar__{t}" for t in CALENDAR_DENY]
        + [f"mcp__claude_ai_Notion__{t}" for t in NOTION_DENY]
        + [f"mcp__obsidian__{t}" for t in OBSIDIAN_DENY]
    )
    return {"permissions": {"allow": ALLOW, "deny": deny}}


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    tg_dir = sys.argv[1]
    if len(sys.argv) > 2 and sys.argv[2] == "--check":
        current = json.load(open(os.path.join(HERE, "permissions.json")))["permissions"]["deny"]
        missing = [t for t in build(tg_dir)["permissions"]["deny"] if t not in current]
        if missing:
            print("permissions.json does not deny these tools yet:\n  " + "\n  ".join(missing))
            print("Regenerate: python3 integrations/personal-sync/gen_permissions.py <telegram-mcp dir>")
            sys.exit(1)
        print(f"ok: all {len(current)} deny rules present")
        return
    out = sys.argv[2] if len(sys.argv) > 2 else os.path.join(HERE, "permissions.json")
    data = build(tg_dir)
    with open(out, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)
        f.write("\n")
    print(f"wrote {out}: {len(data['permissions']['deny'])} deny rules")


if __name__ == "__main__":
    main()
