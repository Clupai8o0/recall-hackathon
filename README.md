# Recall Hackathon

Local-first ambient task intelligence — migrated from [recall-app](https://github.com/Clupai8o0/recall-app).

- **Mac daemon** — menu bar app + local API + screen capture + OCR (no Dock icon)
- **Web tracker** — Next.js app with [Resend design system](https://getdesign.md/resend/design-md)
- **Gemini only** — cloud AI via `GEMINI_API_KEY` (no Ollama)

## Structure

```
recall-hackathon/
├── apps/web/          Next.js web UI + landing page
├── daemon/            Swift headless daemon (RecallDaemon)
├── DESIGN.md          Resend design tokens
└── Makefile
```

## Quick start

From the repo root, one command starts both the Mac daemon and web UI:

```bash
npm install          # first time only (web deps)
./dev                # or: make dev  |  npm run dev
```

Open [http://localhost:3000](http://localhost:3000) for the landing page, or [/app](http://localhost:3000/app) for the tracker. Copy the API token from the daemon output or use **Recall → Copy API Token** in the menu bar.

Optional: set `GEMINI_API_KEY` before starting for cloud extraction.

### Run separately

```bash
make daemon   # Mac API + capture only
make web      # Next.js UI only
```

## CLI

```bash
cd daemon
swift run recallctl ocr          # Test screenshot + OCR
swift run recallctl token print  # Print API token
```

## Environment

| Variable | Where | Purpose |
|----------|-------|---------|
| `GEMINI_API_KEY` | Mac daemon + web | Gemini extraction & chat |
| `RECALL_TOKEN` | curl examples | Bearer token for API |

## License

AGPL-3.0-or-later
