"use client";

import Link from "next/link";
import { motion } from "framer-motion";
import {
  ArrowRight,
  Brain,
  Eye,
  Github,
  Inbox,
  LayoutGrid,
  ScanText,
  Sparkles,
  Terminal,
  Zap,
} from "lucide-react";
import { cn } from "@/lib/cn";

const GITHUB_URL = "https://github.com/Clupai8o0/recall-hackathon";

const fadeUp = {
  hidden: { opacity: 0, y: 24 },
  show: { opacity: 1, y: 0, transition: { duration: 0.5 } },
};

/* ── Mini app component — Inbox rows ──────────────────────────────────── */
const INBOX_TASKS = [
  "Finish OCR pipeline tests",
  "Update README with daemon flags",
  "Review PR #12 — vault schema",
  "Add Gemini retry on 429",
];

function MiniInbox() {
  return (
    <div className="flex flex-col gap-1.5 pointer-events-none select-none">
      {INBOX_TASKS.map((t, i) => (
        <div
          key={i}
          className="flex items-center gap-2 overflow-hidden rounded-md border border-[var(--color-hairline-strong)] bg-[var(--color-canvas)] pl-0 pr-2 py-2"
        >
          {/* proposed accent stripe */}
          <span className="h-full w-0.5 shrink-0 self-stretch bg-[var(--color-accent-orange)] opacity-70 rounded-r" />
          <span className="flex-1 truncate pl-1.5 text-[12px] text-[var(--color-body)]">{t}</span>
          <span className="flex h-6 w-6 shrink-0 items-center justify-center rounded-md border border-[rgba(17,255,153,0.2)] text-[10px] text-[var(--color-accent-green)]">✓</span>
          <span className="flex h-6 w-6 shrink-0 items-center justify-center rounded-md border border-[var(--color-hairline)] text-[10px] text-[var(--color-mute)]">✕</span>
        </div>
      ))}
    </div>
  );
}

/* ── Mini app component — Kanban board ───────────────────────────────── */
const BOARD_COLS: { label: string; dot: string; tasks: string[] }[] = [
  { label: "Todo", dot: "var(--color-mute)", tasks: ["Vault export", "Token refresh"] },
  { label: "In Progress", dot: "var(--color-accent-blue)", tasks: ["OCR pipeline"] },
  { label: "Done", dot: "var(--color-accent-green)", tasks: ["Daemon API", "Auth layer"] },
];

function MiniBoard() {
  return (
    <div className="flex gap-2 pointer-events-none select-none">
      {BOARD_COLS.map((col) => (
        <div key={col.label} className="flex-1 min-w-0">
          <div className="flex items-center gap-1.5 mb-1.5 px-0.5">
            <span className="h-1.5 w-1.5 rounded-full shrink-0" style={{ background: col.dot }} />
            <span className="text-[10px] text-[var(--color-charcoal)] uppercase tracking-wide truncate">{col.label}</span>
          </div>
          <div className="flex flex-col gap-1">
            {col.tasks.map((t) => (
              <div key={t} className="rounded border border-[var(--color-hairline-strong)] bg-[var(--color-canvas)] px-2 py-1.5">
                <span className="text-[11px] text-[var(--color-body)] leading-snug">{t}</span>
              </div>
            ))}
          </div>
        </div>
      ))}
    </div>
  );
}

/* ── Mini app component — OCR scan ───────────────────────────────────── */
function MiniOCR() {
  return (
    <div className="pointer-events-none select-none flex flex-col gap-2.5">
      {/* fake screen frame */}
      <div className="relative rounded-md border border-[var(--color-hairline-strong)] bg-[var(--color-surface-deep)] overflow-hidden" style={{ height: 110 }}>
        <div className="absolute top-2 left-2 flex items-center gap-1 opacity-50">
          <span className="h-1.5 w-1.5 rounded-full bg-[var(--color-accent-red)]" />
          <span className="h-1.5 w-1.5 rounded-full bg-[var(--color-accent-yellow)]" />
          <span className="h-1.5 w-1.5 rounded-full bg-[var(--color-accent-green)]" />
        </div>
        {/* screen content lines */}
        {[28, 42, 56, 70, 84, 98].map((top) => (
          <div
            key={top}
            className="absolute left-3 h-[6px] rounded-sm bg-[rgba(255,255,255,0.07)]"
            style={{ top, right: top % 28 === 0 ? 32 : 16 }}
          />
        ))}
        {/* animated scan line */}
        <div
          className="absolute inset-x-0 h-px bg-[var(--color-accent-green)]"
          style={{ top: "55%", boxShadow: "0 0 12px 2px rgba(17,255,153,0.4)" }}
        />
      </div>
      {/* extracted output */}
      <div className="rounded-md border border-[var(--color-hairline)] bg-[var(--color-surface-elevated)] px-3 py-2.5 flex flex-col gap-1.5">
        {[
          { label: "conf", value: "98.4%", color: "var(--color-accent-green)" },
          { label: "words", value: "312 extracted", color: "var(--color-charcoal)" },
          { label: "tasks", value: "3 proposed", color: "var(--color-accent-orange)" },
        ].map(({ label, value, color }) => (
          <div key={label} className="flex items-center justify-between">
            <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-[var(--color-mute)]">{label}</span>
            <span className="font-mono text-[11px]" style={{ color }}>{value}</span>
          </div>
        ))}
      </div>
    </div>
  );
}

/* ── Mini app component — Memory facts ───────────────────────────────── */
const MEMORY_FACTS = [
  { label: "Project", value: "recall-hackathon" },
  { label: "Peak hours", value: "9 am – 1 pm" },
  { label: "Main langs", value: "Swift · TypeScript" },
  { label: "Last active", value: "OCR pipeline" },
];

function MiniMemory() {
  return (
    <div className="flex flex-col gap-1.5 pointer-events-none select-none">
      {MEMORY_FACTS.map((f) => (
        <div key={f.label} className="flex items-baseline gap-2 rounded-md border border-[var(--color-hairline)] bg-[var(--color-surface-elevated)] px-3 py-2">
          <span className="text-[10px] uppercase tracking-[0.14em] text-[var(--color-mute)] w-20 shrink-0">{f.label}</span>
          <span className="text-[12px] text-[var(--color-ink)] truncate">{f.value}</span>
        </div>
      ))}
    </div>
  );
}

/* ── Mini app component — Chat thread ───────────────────────────────── */
const CHAT_THREAD = [
  { role: "user", text: "What did I work on today?" },
  { role: "ai", text: "3h on the OCR pipeline, 2 PRs reviewed, and you opened a vault export issue." },
  { role: "user", text: "Any blockers?" },
  { role: "ai", text: "Gemini 429 on burst — retry with backoff is next." },
];

function MiniChat() {
  return (
    <div className="pointer-events-none select-none overflow-hidden rounded-lg border border-[var(--color-hairline-strong)] bg-[var(--color-surface-deep)] flex flex-col">
      {/* chrome header */}
      <div className="flex items-center gap-2 border-b border-[var(--color-hairline)] px-3 py-2">
        <span className="status-dot" style={{ width: 6, height: 6 }} />
        <span className="font-mono text-[10px] text-[var(--color-charcoal)]">gemini · recall-vault</span>
      </div>
      {/* messages */}
      <div className="flex flex-col gap-2 p-3">
        {CHAT_THREAD.map((msg, i) => (
          <div key={i} className={cn("flex", msg.role === "user" ? "justify-end" : "justify-start")}>
            <div
              className={cn(
                "max-w-[88%] rounded-xl px-3 py-1.5 text-[11px] leading-relaxed",
                msg.role === "user"
                  ? "bg-[var(--color-ink)] text-[var(--color-canvas)] rounded-br-sm"
                  : "bg-[var(--color-surface-elevated)] border border-[var(--color-hairline-strong)] text-[var(--color-body)] rounded-bl-sm"
              )}
            >
              {msg.text}
            </div>
          </div>
        ))}
      </div>
    </div>
  );
}

/* ── Mini app component — Capture pipeline (big card) ───────────────── */
function MiniCapture() {
  const steps = [
    { label: "capture", color: "var(--color-charcoal)", desc: "all displays sampled", badge: "4s" },
    { label: "dedup", color: "var(--color-mute)", desc: "pHash diff — 92% dropped", badge: "fast" },
    { label: "ocr", color: "var(--color-accent-green)", desc: "Apple Vision in-memory", badge: "on-device" },
    { label: "extract", color: "var(--color-accent-orange)", desc: "Gemini → structured JSON", badge: "cloud" },
    { label: "vault", color: "var(--color-accent-blue)", desc: "SQLite — text only, no pixels", badge: "local" },
  ];
  const proposed = [
    { proj: "Recall v2", title: "Spec the token refresh endpoint" },
    { proj: "Ontracker", title: "Fix playwright selector on results page" },
    { proj: "Recall v2", title: "Add export to markdown command" },
  ];
  return (
    <div className="pointer-events-none select-none flex flex-col gap-3 h-full">
      {/* live indicator */}
      <div className="flex items-center gap-2">
        <span className="status-dot animate-pulse-dot" />
        <span className="font-mono text-[11px] text-[var(--color-charcoal)]">daemon running</span>
        <span className="ml-auto font-mono text-[10px] text-[var(--color-stone)]">pid 3841</span>
      </div>
      {/* pipeline table */}
      <div className="overflow-hidden rounded-lg border border-[var(--color-hairline-strong)] bg-[var(--color-surface-deep)]">
        {steps.map((s, i) => (
          <div
            key={s.label}
            className={cn("flex items-center gap-3 px-4 py-2.5", i > 0 && "border-t border-[var(--color-hairline)]")}
          >
            <span className="font-mono text-[12px] w-14 shrink-0" style={{ color: s.color }}>{s.label}</span>
            <span className="flex-1 truncate text-[11px] text-[var(--color-stone)]">{s.desc}</span>
            <span className="shrink-0 rounded-full border border-[var(--color-hairline)] px-1.5 py-0.5 font-mono text-[9px] text-[var(--color-mute)]">{s.badge}</span>
          </div>
        ))}
      </div>
      {/* stat pills */}
      <div className="flex gap-2">
        {["24 frames/min", "~0.4% CPU", "0 files written"].map((s) => (
          <span key={s} className="pill text-[10px]">{s}</span>
        ))}
      </div>
      {/* recently proposed — fills remaining height */}
      <div className="flex flex-col gap-1.5 flex-1">
        <p className="font-mono text-[10px] uppercase tracking-[0.16em] text-[var(--color-mute)] mb-0.5">
          Recently proposed
        </p>
        {proposed.map((t) => (
          <div
            key={t.title}
            className="flex items-start gap-2 rounded-md border border-[var(--color-hairline-strong)] bg-[var(--color-canvas)] px-3 py-2"
          >
            <span className="mt-[3px] h-1.5 w-1.5 shrink-0 rounded-full bg-[var(--color-accent-orange)] opacity-70" />
            <div className="min-w-0">
              <p className="truncate text-[11px] text-[var(--color-body)]">{t.title}</p>
              <p className="text-[10px] text-[var(--color-mute)]">{t.proj}</p>
            </div>
          </div>
        ))}
      </div>
    </div>
  );
}

/* ── Bento card shell — height driven by grid row, no overflow ───────── */
function BentoCard({
  className,
  icon: Icon,
  title,
  description,
  mini,
  delay = 0,
  accent,
}: {
  className?: string;
  icon: React.ComponentType<{ className?: string }>;
  title: string;
  description: string;
  mini: React.ReactNode;
  delay?: number;
  accent?: string;
}) {
  return (
    <motion.div
      variants={fadeUp}
      initial="hidden"
      whileInView="show"
      viewport={{ once: true, margin: "-60px" }}
      transition={{ delay }}
      className={cn(
        "group relative flex flex-col overflow-hidden",
        "rounded-xl border border-[var(--color-hairline-strong)] bg-[var(--color-surface-card)]",
        "transition-[background-color,border-color] duration-200 hover:bg-[#0e0e12] hover:border-[rgba(255,255,255,0.2)]",
        className
      )}
    >
      {accent && (
        <div
          className="pointer-events-none absolute inset-x-0 top-0 h-32 opacity-30"
          style={{ background: `radial-gradient(ellipse 90% 90% at 50% -20%, ${accent}, transparent)` }}
        />
      )}
      {/* Header */}
      <div className="relative z-10 shrink-0 px-5 pt-5 pb-2">
        <Icon className="h-[15px] w-[15px] text-[var(--color-ink)] mb-3 opacity-70" />
        <h3 className="truncate text-[14px] font-medium tracking-[-0.01em] text-[var(--color-ink)] mb-1">
          {title}
        </h3>
        <p className="line-clamp-2 text-[11px] leading-[1.45] text-[var(--color-charcoal)]">
          {description}
        </p>
      </div>
      {/* Gradient bridge */}
      <div className="pointer-events-none h-3 shrink-0 bg-gradient-to-b from-transparent to-[var(--color-surface-card)] group-hover:to-[#0e0e12] transition-colors" />
      {/* Mini zone — fills remaining height, bottom-faded */}
      <div className="relative min-h-0 flex-1 overflow-hidden px-4 pb-3">
        {mini}
        <div className="pointer-events-none absolute inset-x-0 bottom-0 h-8 bg-gradient-to-t from-[var(--color-surface-card)] to-transparent group-hover:from-[#0e0e12] transition-colors" />
      </div>
    </motion.div>
  );
}

function CodeBlock({
  filename,
  children,
}: {
  filename?: string;
  children: React.ReactNode;
}) {
  return (
    <div className="code-window">
      <div className="code-window-chrome">
        <span className="code-traffic" style={{ background: "var(--color-accent-red)" }} />
        <span className="code-traffic" style={{ background: "var(--color-accent-yellow)" }} />
        <span className="code-traffic" style={{ background: "var(--color-accent-green)" }} />
        {filename && (
          <span className="ml-3 text-[12px] text-[var(--color-charcoal)]">
            {filename}
          </span>
        )}
      </div>
      <pre className="px-6 py-5 text-[13px] leading-[1.7] overflow-x-auto">
        {children}
      </pre>
    </div>
  );
}

export default function LandingPage() {
  return (
    <div className="relative min-h-screen overflow-x-hidden bg-[var(--color-canvas)]">
      {/* ─── Nav ─────────────────────────────────────────────────────────── */}
      <header className="relative z-20 border-b border-[var(--color-hairline)]">
        <div className="mx-auto flex h-16 max-w-6xl items-center justify-between px-6">
          <div className="flex items-center gap-2">
            <div className="flex h-7 w-7 items-center justify-center rounded-md border border-[var(--color-hairline-strong)] bg-[var(--color-surface-card)]">
              <Sparkles className="h-3.5 w-3.5 text-[var(--color-ink)]" />
            </div>
            <span className="font-mono text-[13px] tracking-tight text-[var(--color-ink)]">
              recall
            </span>
            <span className="pill ml-2 text-[11px]">
              <span className="status-dot animate-pulse-dot" /> open source
            </span>
          </div>
          <nav className="flex items-center gap-1 sm:gap-2">
            <a
              href="#install"
              className="hidden sm:inline-flex items-center px-3 h-9 text-[13px] text-[var(--color-body)] hover:text-[var(--color-ink)] transition-colors"
            >
              Install
            </a>
            <a
              href="#features"
              className="hidden sm:inline-flex items-center px-3 h-9 text-[13px] text-[var(--color-body)] hover:text-[var(--color-ink)] transition-colors"
            >
              Features
            </a>
            <a
              href={GITHUB_URL}
              target="_blank"
              rel="noreferrer"
              className="btn btn-ghost"
            >
              <Github className="h-4 w-4" />
              <span className="hidden sm:inline">GitHub</span>
            </a>
            <Link href="/app" className="btn btn-primary">
              Open tracker
              <ArrowRight className="h-3.5 w-3.5" />
            </Link>
          </nav>
        </div>
      </header>

      {/* ─── Hero ────────────────────────────────────────────────────────── */}
      <section className="relative overflow-hidden">
        <div className="glow-orange h-[640px]" />
        <div className="absolute inset-0 bg-grid" />
        <div className="relative z-10 mx-auto max-w-6xl px-6 pt-24 pb-28 sm:pt-28 sm:pb-32">
          <motion.div
            initial={{ opacity: 0, y: 20 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.6 }}
            className="max-w-4xl"
          >
            <div className="mb-6 flex items-center gap-3">
              <span className="pill">
                <Sparkles className="h-3 w-3 text-[var(--color-accent-orange)]" />
                Local-first · Gemini-powered
              </span>
            </div>

            <h1 className="font-display text-[clamp(48px,9vw,108px)] text-[var(--color-ink)]">
              Your screen becomes
              <br />
              <span className="italic text-[var(--color-ink)]">
                structured memory.
              </span>
            </h1>

            <p className="mt-8 max-w-xl text-[18px] leading-[1.55] text-[var(--color-body)]">
              Recall watches your Mac, OCRs every frame in memory, and proposes
              tasks before you ask. No screenshots written to disk. Cloud AI
              only when you opt in with your own Gemini key.
            </p>

            <div className="mt-10 flex flex-wrap items-center gap-3">
              <Link href="/app" className="btn btn-primary h-11 px-5 text-[14px]">
                Launch tracker
                <ArrowRight className="h-4 w-4" />
              </Link>
              <a
                href={GITHUB_URL}
                target="_blank"
                rel="noreferrer"
                className="btn btn-outline h-11 px-5 text-[14px]"
              >
                <Github className="h-4 w-4" />
                Clone on GitHub
              </a>
              <a
                href="#install"
                className="ml-1 text-[14px] text-[var(--color-charcoal)] hover:text-[var(--color-ink)] underline underline-offset-4 decoration-[var(--color-hairline-strong)] hover:decoration-[var(--color-ink)] transition-colors"
              >
                or read the install guide ↓
              </a>
            </div>

            <div className="mt-16 grid grid-cols-2 sm:grid-cols-4 gap-x-8 gap-y-6 max-w-2xl">
              {[
                ["100%", "On-device OCR"],
                ["0", "Screenshots written"],
                ["1", "API key — yours"],
                ["AGPL", "Source license"],
              ].map(([num, label]) => (
                <div key={label}>
                  <div className="font-display text-[34px] leading-none text-[var(--color-ink)]">
                    {num}
                  </div>
                  <div className="mt-1 text-[12px] text-[var(--color-mute)] tracking-wide uppercase">
                    {label}
                  </div>
                </div>
              ))}
            </div>
          </motion.div>
        </div>
      </section>

      {/* ─── Pipeline preview ────────────────────────────────────────────── */}
      <section className="relative border-t border-[var(--color-hairline)]">
        <div className="mx-auto max-w-6xl px-6 py-24 sm:py-32">
          <div className="grid lg:grid-cols-[1fr_1.1fr] gap-12 lg:gap-16 items-center">
            <motion.div
              initial={{ opacity: 0, y: 16 }}
              whileInView={{ opacity: 1, y: 0 }}
              viewport={{ once: true }}
              transition={{ duration: 0.5 }}
            >
              <p className="font-mono text-[11px] uppercase tracking-[0.2em] text-[var(--color-mute)] mb-4">
                The pipeline
              </p>
              <h2 className="font-display text-[clamp(36px,5vw,64px)] text-[var(--color-ink)] mb-6">
                Capture, read,
                <br />
                <span className="italic">remember.</span>
              </h2>
              <p className="text-[16px] leading-[1.6] text-[var(--color-body)] max-w-md">
                A small Swift daemon samples every display, deduplicates with
                perceptual hashes, runs Apple Vision OCR in-memory, and only
                then hands the extracted text to Gemini. Your Mac stays the
                source of truth.
              </p>
              <ul className="mt-8 space-y-3 text-[14px] text-[var(--color-body)]">
                {[
                  "Perceptual-hash dedup — only changed frames flow downstream",
                  "Apple Vision on-device OCR — pixels never leave the Mac",
                  "Gemini structured extraction — JSON tasks, not chat blobs",
                  "Local SQLite vault — replayable, exportable, deletable",
                ].map((line) => (
                  <li key={line} className="flex gap-3">
                    <span className="mt-1 h-1 w-1 shrink-0 rounded-full bg-[var(--color-ink)]" />
                    {line}
                  </li>
                ))}
              </ul>
            </motion.div>

            <motion.div
              initial={{ opacity: 0, y: 24 }}
              whileInView={{ opacity: 1, y: 0 }}
              viewport={{ once: true }}
              transition={{ duration: 0.5 }}
              className="relative"
            >
              <div className="absolute -inset-8 -z-10 opacity-60">
                <div className="glow-blue h-full" />
              </div>
              <CodeBlock filename="pipeline.swift">
                <span className="text-[var(--color-mute)]">{`// runs every 4s, headless`}</span>
                {"\n"}
                <span className="text-[var(--color-accent-blue)]">capture</span>
                <span className="text-[var(--color-body)]">{`(`}</span>
                <span className="text-[var(--color-accent-green)]">displays</span>
                <span className="text-[var(--color-body)]">{`)`}</span>
                {"\n  "}
                <span className="text-[var(--color-charcoal)]">.dedup</span>
                <span className="text-[var(--color-body)]">{`(pHash) `}</span>
                <span className="text-[var(--color-mute)]">{`// drop ~92%`}</span>
                {"\n  "}
                <span className="text-[var(--color-charcoal)]">.ocr</span>
                <span className="text-[var(--color-body)]">{`(VNRecognizeText)`}</span>
                {"\n  "}
                <span className="text-[var(--color-charcoal)]">.extract</span>
                <span className="text-[var(--color-body)]">{`(`}</span>
                <span className="text-[var(--color-accent-orange)]">Gemini</span>
                <span className="text-[var(--color-body)]">{`)`}</span>
                {"\n  "}
                <span className="text-[var(--color-charcoal)]">.into</span>
                <span className="text-[var(--color-body)]">{`(`}</span>
                <span className="text-[var(--color-accent-green)]">Inbox</span>
                <span className="text-[var(--color-body)]">{`)`}</span>
                {"\n\n"}
                <span className="text-[var(--color-mute)]">
                  {`// nothing written to disk except`}
                </span>
                {"\n"}
                <span className="text-[var(--color-mute)]">
                  {`// the extracted text vault.`}
                </span>
              </CodeBlock>
              <div className="mt-4 flex items-center gap-3 text-[12px] text-[var(--color-mute)]">
                <span className="status-dot" />
                Daemon idle — 24 MB RSS · 0.4% CPU avg
              </div>
            </motion.div>
          </div>
        </div>
      </section>

      {/* ─── Features bento ──────────────────────────────────────────────── */}
      <section
        id="features"
        className="relative border-t border-[var(--color-hairline)]"
      >
        <div className="mx-auto max-w-6xl px-6 py-24 sm:py-32">
          <div className="mb-12 flex items-end justify-between gap-8">
            <div>
              <p className="font-mono text-[11px] uppercase tracking-[0.2em] text-[var(--color-mute)] mb-4">
                Built for focus
              </p>
              <h2 className="font-display text-[clamp(36px,5vw,64px)] text-[var(--color-ink)] max-w-xl">
                Everything you missed,
                <br />
                <span className="italic">already filed.</span>
              </h2>
            </div>
            <Link
              href="/app"
              className="hidden sm:inline-flex items-center gap-1 text-[14px] text-[var(--color-charcoal)] hover:text-[var(--color-ink)] transition-colors"
            >
              Try the tracker <ArrowRight className="h-3.5 w-3.5" />
            </Link>
          </div>

          {/*
            Bento box — one outer border, 1px hairline dividers between cells.
            grid-template-rows: row1=250px row2=250px row3=270px
            Capture spans rows 1–2 (501px tall including the 1px gap).
          */}
          <div
            className="grid grid-cols-3 gap-4"
            style={{ gridTemplateRows: "250px 250px 270px" }}
          >
              {/* ① Capture — 2 cols × 2 rows */}
              <BentoCard
                className="col-span-2 row-span-2"
                icon={Eye}
                title="Screen capture pipeline"
                description="Samples every display, deduplicates with perceptual hashes, OCRs in memory, proposes structured tasks via Gemini."
                mini={<MiniCapture />}
                delay={0.04}
                accent="rgba(255,89,0,0.20)"
              />
              {/* ② Inbox — 1 col × 1 row */}
              <BentoCard
                icon={Inbox}
                title="Smart inbox"
                description="AI-proposed tasks surface here. Approve or dismiss in bulk."
                mini={<MiniInbox />}
                delay={0.08}
                accent="rgba(17,255,153,0.12)"
              />
              {/* ③ Board — 1 col × 1 row */}
              <BentoCard
                icon={LayoutGrid}
                title="Kanban board"
                description="Linear-style board with status columns and focus pins."
                mini={<MiniBoard />}
                delay={0.12}
                accent="rgba(0,117,255,0.14)"
              />
              {/* ④ OCR — 1 col × 1 row */}
              <BentoCard
                icon={ScanText}
                title="Local OCR"
                description="Apple Vision on-device. Pixels never leave your Mac."
                mini={<MiniOCR />}
                delay={0.16}
              />
              {/* ⑤ Memory — 1 col × 1 row */}
              <BentoCard
                icon={Brain}
                title="Memory engine"
                description="Gemini builds a living profile — facts, patterns, context."
                mini={<MiniMemory />}
                delay={0.20}
                accent="rgba(255,197,61,0.10)"
              />
              {/* ⑥ Chat — 1 col × 1 row */}
              <BentoCard
                icon={Zap}
                title="Gemini assistant"
                description="Chat with your vault directly. Bring your own API key."
                mini={<MiniChat />}
                delay={0.24}
                accent="rgba(0,117,255,0.12)"
              />
          </div>
        </div>
      </section>

      {/* ─── Install (GitHub) ────────────────────────────────────────────── */}
      <section
        id="install"
        className="relative border-t border-[var(--color-hairline)]"
      >
        <div className="absolute inset-x-0 top-0 h-[480px] glow-green opacity-80" />
        <div className="relative mx-auto max-w-6xl px-6 py-24 sm:py-32">
          <div className="mb-12 max-w-2xl">
            <p className="font-mono text-[11px] uppercase tracking-[0.2em] text-[var(--color-mute)] mb-4">
              Run it locally
            </p>
            <h2 className="font-display text-[clamp(36px,5vw,64px)] text-[var(--color-ink)] mb-6">
              The daemon lives on
              <br />
              <span className="italic">your machine.</span>
            </h2>
            <p className="text-[16px] leading-[1.6] text-[var(--color-body)]">
              This site is the landing page — Recall itself is open source and
              runs locally. Clone the repo, start the daemon, and connect the
              tracker.
            </p>
            <a
              href={GITHUB_URL}
              target="_blank"
              rel="noreferrer"
              className="mt-6 inline-flex items-center gap-2 rounded-lg border border-[var(--color-hairline-strong)] bg-[var(--color-surface-card)] px-4 py-3 font-mono text-[13px] text-[var(--color-ink)] hover:border-[rgba(255,255,255,0.3)] transition-colors"
            >
              <Github className="h-4 w-4" />
              github.com/Clupai8o0/recall-hackathon
              <ArrowRight className="h-3.5 w-3.5" />
            </a>
          </div>

          <div className="grid md:grid-cols-3 gap-4">
            <div className="card p-6">
              <div className="mb-3 flex items-center gap-2 text-[12px] text-[var(--color-mute)]">
                <span className="font-mono text-[var(--color-accent-green)]">01</span>
                Clone
              </div>
              <h3 className="text-[16px] font-medium text-[var(--color-ink)] mb-4">
                Pull the monorepo
              </h3>
              <CodeBlock>
                <span className="text-[var(--color-mute)]">$</span>{" "}
                <span className="text-[var(--color-ink)]">git clone</span>
                {"\n  "}
                <span className="text-[var(--color-accent-blue)]">
                  https://github.com/Clupai8o0/
                </span>
                {"\n  "}
                <span className="text-[var(--color-accent-blue)]">
                  recall-hackathon.git
                </span>
                {"\n"}
                <span className="text-[var(--color-mute)]">$</span>{" "}
                <span className="text-[var(--color-ink)]">cd</span>
                {"  "}
                <span className="text-[var(--color-body)]">recall-hackathon</span>
              </CodeBlock>
            </div>

            <div className="card p-6">
              <div className="mb-3 flex items-center gap-2 text-[12px] text-[var(--color-mute)]">
                <span className="font-mono text-[var(--color-accent-orange)]">02</span>
                Start the daemon
              </div>
              <h3 className="text-[16px] font-medium text-[var(--color-ink)] mb-4">
                Swift, headless
              </h3>
              <CodeBlock>
                <span className="text-[var(--color-mute)]">$</span>{" "}
                <span className="text-[var(--color-ink)]">cd</span>{" "}
                <span className="text-[var(--color-body)]">daemon</span>
                {"\n"}
                <span className="text-[var(--color-mute)]">$</span>{" "}
                <span className="text-[var(--color-ink)]">export</span>{" "}
                <span className="text-[var(--color-accent-yellow)]">
                  GEMINI_API_KEY
                </span>
                <span className="text-[var(--color-body)]">=...</span>
                {"\n"}
                <span className="text-[var(--color-mute)]">$</span>{" "}
                <span className="text-[var(--color-ink)]">swift run</span>{" "}
                <span className="text-[var(--color-body)]">RecallDaemon</span>
                {"\n\n"}
                <span className="text-[var(--color-mute)]">
                  {`# copy the rk_… token printed`}
                </span>
              </CodeBlock>
            </div>

            <div className="card p-6">
              <div className="mb-3 flex items-center gap-2 text-[12px] text-[var(--color-mute)]">
                <span className="font-mono text-[var(--color-accent-blue)]">03</span>
                Connect the UI
              </div>
              <h3 className="text-[16px] font-medium text-[var(--color-ink)] mb-4">
                Open the tracker
              </h3>
              <CodeBlock>
                <span className="text-[var(--color-mute)]">$</span>{" "}
                <span className="text-[var(--color-ink)]">cd</span>{" "}
                <span className="text-[var(--color-body)]">apps/web</span>
                {"\n"}
                <span className="text-[var(--color-mute)]">$</span>{" "}
                <span className="text-[var(--color-ink)]">npm install</span>
                {"\n"}
                <span className="text-[var(--color-mute)]">$</span>{" "}
                <span className="text-[var(--color-ink)]">npm run dev</span>
                {"\n\n"}
                <span className="text-[var(--color-mute)]">
                  {`# open localhost:3000/app`}
                </span>
                {"\n"}
                <span className="text-[var(--color-mute)]">
                  {`# paste the token to connect`}
                </span>
              </CodeBlock>
            </div>
          </div>

          <div className="mt-12 flex flex-wrap items-center gap-6 text-[13px] text-[var(--color-charcoal)]">
            <a
              href={`${GITHUB_URL}#readme`}
              target="_blank"
              rel="noreferrer"
              className="inline-flex items-center gap-2 hover:text-[var(--color-ink)] transition-colors"
            >
              <Terminal className="h-4 w-4" /> Full README
            </a>
            <a
              href={`${GITHUB_URL}/blob/main/Makefile`}
              target="_blank"
              rel="noreferrer"
              className="inline-flex items-center gap-2 hover:text-[var(--color-ink)] transition-colors"
            >
              <LayoutGrid className="h-4 w-4" /> Makefile targets
            </a>
            <a
              href={`${GITHUB_URL}/issues`}
              target="_blank"
              rel="noreferrer"
              className="inline-flex items-center gap-2 hover:text-[var(--color-ink)] transition-colors"
            >
              <Github className="h-4 w-4" /> Issues & roadmap
            </a>
          </div>
        </div>
      </section>

      {/* ─── Final CTA ───────────────────────────────────────────────────── */}
      <section className="relative border-t border-[var(--color-hairline)]">
        <div className="absolute inset-x-0 top-0 h-[420px] glow-orange opacity-70" />
        <div className="relative mx-auto max-w-4xl px-6 py-28 sm:py-36 text-center">
          <motion.h2
            initial={{ opacity: 0, y: 12 }}
            whileInView={{ opacity: 1, y: 0 }}
            viewport={{ once: true }}
            className="font-display text-[clamp(44px,7vw,84px)] text-[var(--color-ink)]"
          >
            Ready to <span className="italic">recall?</span>
          </motion.h2>
          <p className="mt-6 mx-auto max-w-lg text-[16px] text-[var(--color-body)] leading-[1.6]">
            Start the daemon on your Mac, paste the token, and let the web
            tracker do the rest.
          </p>
          <div className="mt-10 flex flex-wrap items-center justify-center gap-3">
            <Link href="/app" className="btn btn-primary h-11 px-5 text-[14px]">
              Open tracker <ArrowRight className="h-4 w-4" />
            </Link>
            <a
              href={GITHUB_URL}
              target="_blank"
              rel="noreferrer"
              className="btn btn-ghost h-11 px-5 text-[14px]"
            >
              <Github className="h-4 w-4" />
              Star on GitHub
            </a>
          </div>
        </div>
      </section>

      {/* ─── Footer ──────────────────────────────────────────────────────── */}
      <footer className="border-t border-[var(--color-hairline)]">
        <div className="mx-auto max-w-6xl px-6 py-12">
          <div className="flex flex-col gap-6 sm:flex-row sm:items-center sm:justify-between">
            <div className="flex items-center gap-3">
              <div className="flex h-7 w-7 items-center justify-center rounded-md border border-[var(--color-hairline-strong)] bg-[var(--color-surface-card)]">
                <Sparkles className="h-3.5 w-3.5 text-[var(--color-ink)]" />
              </div>
              <span className="font-mono text-[13px] text-[var(--color-ink)]">
                recall
              </span>
              <span className="text-[12px] text-[var(--color-ash)] ml-2">
                local-first · gemini-powered · AGPL-3.0
              </span>
            </div>
            <div className="flex items-center gap-5 text-[13px] text-[var(--color-charcoal)]">
              <a
                href={GITHUB_URL}
                target="_blank"
                rel="noreferrer"
                className="inline-flex items-center gap-1.5 hover:text-[var(--color-ink)] transition-colors"
              >
                <Github className="h-3.5 w-3.5" /> GitHub
              </a>
              <a
                href="#install"
                className="hover:text-[var(--color-ink)] transition-colors"
              >
                Install
              </a>
              <Link
                href="/app"
                className="hover:text-[var(--color-ink)] transition-colors"
              >
                Tracker
              </Link>
            </div>
          </div>
        </div>
      </footer>
    </div>
  );
}
