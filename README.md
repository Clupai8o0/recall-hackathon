# Recall Hackathon

Local-first ambient task intelligence — migrated from [recall-app](https://github.com/Clupai8o0/recall-app).

- **Mac daemon** — headless API + screen capture + OCR (no macOS UI)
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

### 1. Mac daemon

```bash
cd daemon
export GEMINI_API_KEY=your_key_here
swift run RecallDaemon
```

Copy the API token printed to the console.

### 2. Web UI

```bash
cd apps/web
npm install
npm run dev
```

Open [http://localhost:3000](http://localhost:3000) for the landing page, or [/app](http://localhost:3000/app) for the tracker. Paste your API token to connect.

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
