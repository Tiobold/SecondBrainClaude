# Video script / storyboard — "Obsidian as a Second Brain for Claude"

Twenty-two scenes. Each scene = one slide (`docs/video/slides/sceneNN.html`) +
one narration block (`docs/video/audio/sceneNN.wav`, generated offline with
Kokoro's default voice, `af_heart`). The build script stitches them into
`docs/video/obsidian-second-brain.mp4`, holding each slide on screen for the
length of its narration. `scenes.json` is the source of truth; this file
mirrors it. Narration may contain `[pause 0.3]` markers (real silence) and
spells acronyms with spaces ("M C P") so they are read as letters.

---

### Scene 1 — Obsidian as a Second Brain for Claude
**Slide:** "Obsidian as a Second Brain for Claude" / "A SecondBrainClaude guide"

**Narration:**
> Welcome. This is a quick guide to turning Obsidian into a second brain for Claude, so your notes and project context survive across every conversation.

---

### Scene 2 — Why Obsidian + Claude
**Slide:** bullets — Plain markdown files · No API lock-in · Human and AI
edit the same notes · Durable memory across sessions

**Narration:**
> An Obsidian vault is just a folder of plain markdown files. That makes it a perfect long-term memory for Claude: no lock-in, fully searchable, and linkable with wikilinks.

---

### Scene 3 — Two ways to connect
**Slide:** Option A: Filesystem access (simple) / Option B: Local REST API +
MCP server (structured search)

**Narration:**
> There are two ways to connect them. Option A, filesystem access, is the simplest: Claude just reads and writes files in your vault folder. Option B adds the Local REST A P I plugin and the M C P obsidian server, for structured search and tag queries.

---

### Scene 4 — Step 1: Vault structure
**Slide:** folder tree — 00-Inbox, 01-Projects, 02-Areas, 03-Resources,
04-Archive, Daily, Templates

**Narration:**
> Start by giving your vault a simple structure. This repo includes a setup script that creates the PARA folders: inbox, projects, areas, resources, and archive, plus a daily notes folder and templates.

---

### Scene 5 — Run the setup script
**Slide:** command block — `./scripts/setup-vault.sh ~/ObsidianVaults/SecondBrain`

**Narration:**
> Run setup vault dot S H and point it at your vault path. It creates every folder and copies in the note templates automatically.

---

### Scene 6 — Option A: Filesystem access
**Slide:** JSON snippet — `server-filesystem` entry in
`claude_desktop_config.json`

**Narration:**
> For Claude Code, just tell it where your vault lives, it already reads and writes files directly. For Claude Desktop, add the filesystem M C P server to your config, pointed at your vault path.

---

### Scene 7 — Option B: Local REST API + MCP
**Slide:** steps — Install "Local REST API" plugin · Copy the API key · Add
`obsidian-mcp-server` to your config · Restart Claude

**Narration:**
> For richer search, install the Local REST A P I community plugin inside Obsidian, copy its A P I key, and add the obsidian M C P server to your Claude config with that key.

---

### Scene 8 — Verify the connection
**Slide:** example prompts — "List the folders in my vault" · "Create a test
note in 00-Inbox" · "Search notes tagged project"

**Narration:**
> Restart Claude, then verify the connection. Ask it to list your vault folders, create a test note, or search notes by tag.

---

### Scene 9 — Persistent session context
**Slide:** bullets — About · Current Focus · Open Threads · Decisions Log

**Narration:**
> The piece that makes it a second brain across sessions is a small context layer. Four files in Meta slash Claude Context: About, Current Focus, Open Threads, and a Decisions Log. Claude reads them before it responds, and updates them when a session produces a decision. In Claude Code, a one line pointer in your vault's Claude dot M D wires that up for you.

---

### Scene 10 — Claude Code skills
**Slide:** bullets — meeting-prep, teams-meeting-notes · person-notes ·
md-confluence, md-jira · daily-sync, weekly-wrap-up (scheduled) ·
weekly-slack-update

**Narration:**
> The repo also ships Claude Code skills. Meeting prep and Teams meeting notes turn your calendar into briefings and summaries. Person notes keeps one profile per colleague. Markdown to Confluence and Jira moves notes in and out of your tickets and pages. Daily sync and weekly wrap up are built to run on a schedule, and personal sync files your own chats and mail without ever replying. And the weekly Slack update drafts a summary for you to approve before anything is sent.

---

### Scene 11 — In practice: picking up where you left off
**Slide:** Chat simulation — You: "Let's pick up the Atlas migration where we left off." · Claude reads Current Focus, Open Threads, Decisions Log · Claude recalls the Postgres decision and the open cutover question

**Narration:**
> Here is what it looks like in practice. You open a new chat and say, let's pick up the Atlas migration where we left off. Claude quietly reads your context files first. Then it answers with what you decided last week, and what is still open, without you pasting in a single thing.

---

### Scene 12 — In practice: capturing a decision
**Slide:** Chat simulation — You: "Let's go with a March 3 cutover… Remember that." · Claude appends to Decisions Log, patches the project note, edits Open Threads · Claude confirms what it logged

**Narration:**
> Later in the chat you make a call. Claude writes it down in one sentence under today's date, adds it to the project note, and removes the question from open threads, because it is resolved. That is the whole habit: decisions land in the vault, not just in chat history.

---

### Scene 13 — In practice: preparing for a meeting
**Slide:** Chat simulation — You: "Prep me for my 2pm with Dana." · Claude reads the calendar, Dana's person note, and the project note · Claude summarizes who she is and what she flagged

**Narration:**
> Or ask for a meeting prep. Claude finds the event on your calendar, pulls Dana's person note and the project note, and tells you who she is, what she owns, and what she flagged last time. The briefing is saved and linked from today's daily note.

---

### Scene 14 — On a schedule: the daily sync
**Slide:** Scheduled-run simulation — banner: 18:00 weekdays, `claude -p "Run the daily-sync skill."` · Claude reads context, calendar, inbox · appends a `## Daily sync` section to today's daily note · reports nothing moved or deleted

**Narration:**
> Now the part that runs without you. At the end of each workday, a scheduler starts Claude with the daily sync skill. It reads your context, checks the calendar, counts what landed in the inbox, and appends a short section to today's note: what you captured, what happened, and what is open for tomorrow. It only appends. Nothing gets moved or deleted, and anything it could not reach is reported as skipped.

---

### Scene 15 — On a schedule: the weekly wrap-up
**Slide:** Scheduled-run simulation — banner: 17:00 Fridays, `claude -p "Run the weekly-wrap-up skill."` · Claude reads the week's dailies, Decisions Log, Open Threads · creates `Weekly/2026-W40.md` with a Slack draft marked not sent

**Narration:**
> On Friday, the weekly wrap up skill reads the week's daily notes, decisions and open threads, and builds a weekly review note: what was completed, what stalled, and what to do next week. It also prepares a Slack update for your team. But it only saves it as a draft. Nothing is posted until you read it and say send.

---

### Scene 16 — The personal sync
**Slide:** bullets — A second, personal Claude with its own login · WhatsApp and Telegram 1:1s, Gmail, Calendar · Runs every evening, unattended · Reads and files, never sends · Personal notes kept apart from work notes

**Narration:**
> The work side has a twin for your private life. A second Claude, logged in with your personal account, runs every evening on its own. It reads your WhatsApp and Telegram one to one chats, your personal email and your calendar, and files what matters into the vault. It reads and files. It never sends. And everything personal goes into separate personal notes, so your work files stay safe to share.

---

### Scene 17 — On a schedule: the personal sync
**Slide:** Scheduled-run simulation — banner: 20:04 daily, `claude -p "$(cat prompt.md)" --settings permissions.json` · Read WhatsApp: 5 chats · Transcribe voice note 0:42 (local) · View photo: concert tickets · Read Gmail: 2 threads · Create Calendar: Dinner with Sam (TBC) · Edit Open Threads - Personal.md · report ends "Nothing was sent"

**Narration:**
> Here is a nightly run. It reads five chats, transcribes a voice note, and looks at a photo of two concert tickets. It checks the inbox, puts a dinner on the calendar marked to be confirmed, and logs the decisions it found: the Lisbon flights, and who collects the tickets. Then a short report. What it wrote, what it skipped, and the line that matters most: nothing was sent.

---

### Scene 18 — Voice notes and photos, locally
**Slide:** two columns — Voice notes: Transcribed by Whisper on your own machine. The audio never leaves it; only the text reaches Claude. · Photos: Opened only when they may carry a plan, a date or a document, and shown to Claude inline.

**Narration:**
> Voice notes are where plans actually get made, so the sync listens to them. They are transcribed by Whisper on your own computer. The audio never leaves it; only the text does. Photos are opened only when they might hold a plan, a date or a document, like a ticket or a booking.

---

### Scene 19 — Safe by design
**Slide:** bullets — 127 send and delete tools blocked for the nightly run · Blocked tools are removed, not just discouraged · Your own sessions can still send when you ask · doctor checks the bridge, sessions and last run · docs/personal-sync-privacy.md: what goes where

**Narration:**
> Reading someone's messages unattended needs real guardrails, not just a polite instruction. The nightly run blocks every tool that could send, reply, react, delete, or mark a message as read. A hundred and twenty seven of them. Blocked tools are removed from the run entirely, so they cannot be called by mistake. Your own sessions are not affected. A doctor script checks that everything is healthy, and a privacy page explains exactly what stays on your machine.

---

### Scene 20 — One command, Mac or Windows
**Slide:** code — setup-all on macOS (`--personal-sync`) and Windows (`-PersonalSync`), then `doctor.sh`

**Narration:**
> Setting it up is one command, on a Mac or on Windows. It installs what is missing, links WhatsApp and Telegram, and schedules the nightly run. At the end it lists the few steps only you can do, like scanning the WhatsApp code with your phone. Later, run doctor to check everything is still healthy.

---

### Scene 21 — Suggested workflow
**Slide:** bullets — Capture fast into the inbox · Log session summaries in the daily note · Link related notes instead of repeating context · Agree on a small, consistent tag vocabulary

**Narration:**
> For day to day use: capture fast into the inbox, ask Claude to log session summaries into today's daily note, and link related notes instead of repeating context.

---

### Scene 22 — Get started
**Slide:** "SecondBrainClaude" repo · README.md · scripts/setup-all.sh  ·  setup-all.ps1 · integrations/personal-sync/ · .claude/skills/

**Narration:**
> Everything shown here, the setup scripts for Mac and Windows, the personal sync, the templates and the skills, is in the Second Brain Claude repo. Check the read me to get started.

---

## Rebuilding the video

```bash
./scripts/install-video-deps.sh               # once: .venv + node/ffmpeg/Chrome checks
docs/video/build.sh                           # slides -> PNGs -> narration -> MP4
docs/video/build.sh --skip-audio              # reuse existing audio/*.wav
docs/video/gen_audio.sh kokoro af_heart 1.0   # regenerate audio only (default voice; try bf_emma, am_michael...)
```

Regenerates slide PNGs (headless Chromium), narration WAVs, and re-muxes the
final MP4 with `ffmpeg`. Narration uses the offline Kokoro neural voice
(`kokoro_tts.py`; ~350 MB of model files download once into `.models/`).
`gen_audio.sh festival-hts` and `gen_audio.sh espeak` remain as older, more
robotic fallbacks. Everything runs locally; no cloud TTS is used.
To change what the video says or shows, edit `scenes.json` (and keep this
file in sync), then rebuild.

**Want it in your own voice?** See `docs/video/voice-clone/README.md` — a
Coqui XTTS-v2 script that clones narration from a short recording of you.
It needs a machine with normal internet access, then feed the result back in
with `docs/video/build.sh --skip-audio`.
