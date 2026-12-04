# Telegram MCP: local voice transcription and images

telegram-mcp already ships `transcribe_voice`, `open_photo` and
`get_photo_sheet`. Two of its transcription engines are awkward for a
personal sync:

- `groq` (the default) uploads the audio to a third party.
- `telegram` needs Telegram Premium and often drops the last few words.

Switch it to the **local** faster-whisper engine instead, so audio never leaves
your machine:

```bash
cd ~/mcp/telegram-mcp
uv sync --extra whisper --inexact     # installs faster-whisper and av<19

# re-register the server with the whisper engine as default
# (note: the server name goes BEFORE the -e flags; -e is variadic)
claude mcp remove -s user telegram-mcp
claude mcp add -s user telegram-mcp \
  -e TELEGRAM_SESSION_LOCK=shared \
  -e TELEGRAM_TRANSCRIBE_ENGINE=whisper \
  -- "$(command -v uv)" --directory "$HOME/mcp/telegram-mcp" run main.py
```

Optional settings: `TELEGRAM_TRANSCRIBE_WHISPER_MODEL` (default `small`,
multilingual), `TELEGRAM_TRANSCRIBE_LANGUAGE` to force a language.

The first transcription in a session takes a few extra seconds while the model
loads; results are cached per message.

For images nothing needs installing: `open_photo` returns the photo inline and
`get_photo_sheet` shows several at once.
