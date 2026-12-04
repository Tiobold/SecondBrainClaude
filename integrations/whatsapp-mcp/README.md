# WhatsApp MCP: names, voice notes and images

Local patches for [`lharries/whatsapp-mcp`](https://github.com/lharries/whatsapp-mcp)
(tested on upstream commit `7d6a06d`) that make it useful for a daily sync
into the vault:

| Change | Why |
|---|---|
| **Real contact names** in `list_chats`, `list_messages`, `search_contacts` | Upstream only reads its own `chats` table, which has no name for most 1:1 chats (and none for the newer `@lid` addresses). The patch falls back to whatsmeow's synced address book (`whatsmeow_contacts`) and its LID-to-phone map (`whatsmeow_lid_map`), read-only. |
| **`transcribe_voice(message_id, chat_jid)`** tool | Transcribes voice notes with [faster-whisper](https://github.com/SYSTRAN/faster-whisper) on your machine; audio never leaves it. Results are cached in `whatsapp-bridge/store/transcripts.json`. |
| **`view_image(message_id, chat_jid)`** tool | Downloads a photo and returns it inline (scaled, EXIF-rotated) so Claude can look at it without file-read permissions. |
| **Media download fix** (bridge) | Upstream strips the query string from the media direct path, which drops the signed `oh`/`oe` parameters, so every download fails with HTTP 403. |
| **whatsmeow bump** (bridge) | Older whatsmeow builds get `Client outdated (405)` and fall back to asking for a QR scan. The patch moves to a December 2026 build and adds the `context.Context` arguments the newer API needs. |

## Upstream status

Upstream has had no commits since July 2025, and the same fixes already wait
there as open pull requests, for example
[#361](https://github.com/lharries/whatsapp-mcp/pull/361) (media 403),
[#307](https://github.com/lharries/whatsapp-mcp/pull/307) (405, 403 and LID
contact lookup) and [#191](https://github.com/lharries/whatsapp-mcp/pull/191)
(LID phone numbers), so this repo carries a patch rather than adding another
duplicate PR. CI applies it to upstream's HEAD every week; if upstream merges
an equivalent fix, that check is where it will show.

## Apply

```bash
cd ~/mcp/whatsapp-mcp            # your clone of lharries/whatsapp-mcp
git apply /path/to/SecondBrainClaude/integrations/whatsapp-mcp/whatsapp-mcp-local.patch

# bridge: refresh go.sum and rebuild
cd whatsapp-bridge && go mod tidy && go build -o whatsapp-bridge . && cd ..

# MCP server: install the new dependencies (faster-whisper, av<19, pillow)
cd whatsapp-mcp-server && uv sync && cd ..
```

On Windows, clone with `git clone -c core.autocrlf=false ...` so the patch
applies, and build with cgo: `$env:CGO_ENABLED='1'; go build -o whatsapp-bridge.exe .`
(needs gcc on `PATH`; see upstream's Windows notes).

Restart the bridge afterwards (if it runs as a launchd agent:
`launchctl kickstart -k gui/$(id -u)/<your-label>`). Existing sessions usually
reconnect without a new QR scan. Claude picks up the new tools in its next
session.

## Notes

- **Model.** `small` (multilingual) by default; override with
  `WHATSAPP_TRANSCRIBE_WHISPER_MODEL` (e.g. `medium` for better accuracy on a
  machine with more RAM) and force a language with `WHATSAPP_TRANSCRIBE_LANGUAGE=it`.
  The model is downloaded once into the Hugging Face cache and shared with
  telegram-mcp's whisper engine.
- **Outgoing messages** are not written to the bridge's local history, so a
  message you sent will not show up in `list_messages`; check the bridge log
  for `Message sent true`.
- **Sensitive media.** `view_image` and `download_media` keep a copy under
  `whatsapp-bridge/store/<chat>/`. That folder already holds your full message
  history; keep it out of any synced or shared location.
