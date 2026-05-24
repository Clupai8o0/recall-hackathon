"use client";

import Link from "next/link";
import { motion } from "framer-motion";
import {
  ArrowRight,
  Brain,
  Eye,
  Inbox,
  LayoutGrid,
  ScanText,
  Sparkles,
  Zap,
} from "lucide-react";
import { cn } from "@/lib/cn";

const fadeUp = {
  hidden: { opacity: 0, y: 24 },
  show: { opacity: 1, y: 0, transition: { duration: 0.5 } },
};

function BentoCard({
  className,
  children,
  delay = 0,
}: {
  className?: string;
  children: React.ReactNode;
  delay?: number;
}) {
  return (
    <motion.div
      variants={fadeUp}
      initial="hidden"
      whileInView="show"
      viewport={{ once: true, margin: "-40px" }}
      transition={{ delay }}
      whileHover={{ y: -4, transition: { duration: 0.2 } }}
      className={cn(
        "group relative overflow-hidden rounded-2xl border border-border bg-surface p-6",
        "hover:border-border-strong hover:bg-surface-raised transition-colors",
        className
      )}
    >
      <div className="pointer-events-none absolute inset-0 opacity-0 group-hover:opacity-100 transition-opacity animate-shimmer" />
      {children}
    </motion.div>
  );
}

export default function LandingPage() {
  return (
    <div className="min-h-screen bg-background">
      <header className="mx-auto flex max-w-6xl items-center justify-between px-6 py-6">
        <div className="flex items-center gap-2">
          <div className="flex h-8 w-8 items-center justify-center rounded-lg bg-accent-soft text-accent">
            <Sparkles className="h-4 w-4" />
          </div>
          <span className="font-mono text-sm tracking-tight">recall</span>
        </div>
        <nav className="flex items-center gap-4">
          <Link
            href="/app"
            className="font-mono text-xs text-muted hover:text-foreground transition-colors"
          >
            Open app
          </Link>
          <Link
            href="/app"
            className="inline-flex items-center gap-2 rounded-full bg-foreground px-4 py-2 font-mono text-xs text-background hover:opacity-90 transition-opacity"
          >
            Get started
            <ArrowRight className="h-3 w-3" />
          </Link>
        </nav>
      </header>

      <main className="mx-auto max-w-6xl px-6 pb-24">
        <motion.section
          initial={{ opacity: 0, y: 20 }}
          animate={{ opacity: 1, y: 0 }}
          transition={{ duration: 0.6 }}
          className="pt-16 pb-20 text-center"
        >
          <p className="mb-4 font-mono text-xs uppercase tracking-[0.2em] text-muted">
            Local-first · Gemini-powered
          </p>
          <h1 className="mx-auto max-w-3xl text-4xl font-medium tracking-tight sm:text-6xl">
            Your screen becomes
            <span className="block text-accent">structured memory</span>
          </h1>
          <p className="mx-auto mt-6 max-w-xl text-muted leading-relaxed">
            Recall watches your screen, extracts text via OCR, and proposes tasks
            — all on your Mac. No screenshots stored. Cloud AI only when you
            choose Gemini.
          </p>
          <div className="mt-10 flex flex-wrap items-center justify-center gap-4">
            <Link
              href="/app"
              className="inline-flex items-center gap-2 rounded-full bg-accent px-6 py-3 font-mono text-sm text-white hover:brightness-110 transition-all"
            >
              Launch tracker
              <ArrowRight className="h-4 w-4" />
            </Link>
            <a
              href="#demo"
              className="inline-flex items-center gap-2 rounded-full border border-border px-6 py-3 font-mono text-sm text-muted hover:text-foreground hover:border-border-strong transition-all"
            >
              Watch demo
            </a>
          </div>
        </motion.section>

        <section id="demo" className="mb-20">
          <motion.div
            initial={{ opacity: 0, scale: 0.98 }}
            whileInView={{ opacity: 1, scale: 1 }}
            viewport={{ once: true }}
            transition={{ duration: 0.6 }}
            className="relative overflow-hidden rounded-2xl border border-border bg-surface-raised aspect-video"
          >
            <div className="absolute inset-0 flex flex-col items-center justify-center gap-4">
              <div className="flex h-16 w-16 items-center justify-center rounded-full border border-border bg-surface">
                <div className="ml-1 h-0 w-0 border-y-[10px] border-y-transparent border-l-[16px] border-l-foreground" />
              </div>
              <p className="font-mono text-sm text-muted">Demo video placeholder</p>
              <p className="max-w-md text-center text-xs text-muted/70">
                Drop your product demo here — screen capture → OCR → task inbox flow
              </p>
            </div>
            <div className="absolute inset-x-0 top-0 h-px bg-gradient-to-r from-transparent via-accent/40 to-transparent" />
          </motion.div>
        </section>

        <section className="mb-6">
          <h2 className="font-mono text-xs uppercase tracking-[0.2em] text-muted mb-8">
            Built for focus
          </h2>
          <div className="grid grid-cols-1 md:grid-cols-3 gap-4 auto-rows-[minmax(180px,auto)]">
            <BentoCard className="md:col-span-2 md:row-span-2" delay={0.05}>
              <Eye className="h-5 w-5 text-accent mb-4" />
              <h3 className="text-lg font-medium mb-2">Screen capture pipeline</h3>
              <p className="text-sm text-muted leading-relaxed max-w-md">
                Continuous sampling across displays with perceptual-hash dedup.
                Frames are OCR&apos;d in memory — pixels never touch disk.
              </p>
              <div className="mt-8 rounded-xl border border-border bg-background/50 p-4 font-mono text-xs text-muted">
                <span className="text-accent">capture</span> → ocr → gemini → vault
              </div>
            </BentoCard>

            <BentoCard delay={0.1}>
              <Inbox className="h-5 w-5 text-accent mb-4" />
              <h3 className="text-base font-medium mb-2">Smart inbox</h3>
              <p className="text-sm text-muted">
                AI-proposed tasks from your screen. Approve or dismiss in bulk.
              </p>
            </BentoCard>

            <BentoCard delay={0.15}>
              <LayoutGrid className="h-5 w-5 text-accent mb-4" />
              <h3 className="text-base font-medium mb-2">Kanban board</h3>
              <p className="text-sm text-muted">
                Linear-style project boards with drag-and-drop statuses.
              </p>
            </BentoCard>

            <BentoCard delay={0.2}>
              <ScanText className="h-5 w-5 text-accent mb-4" />
              <h3 className="text-base font-medium mb-2">Local OCR</h3>
              <p className="text-sm text-muted">
                Apple Vision on-device. Text extraction stays on your Mac.
              </p>
            </BentoCard>

            <BentoCard className="md:col-span-2" delay={0.25}>
              <Brain className="h-5 w-5 text-accent mb-4" />
              <h3 className="text-base font-medium mb-2">Memory engine</h3>
              <p className="text-sm text-muted max-w-lg">
                Gemini builds a living profile from your activity — facts,
                context, and digests. Rebuild anytime from the web UI.
              </p>
            </BentoCard>

            <BentoCard delay={0.3}>
              <Zap className="h-5 w-5 text-accent mb-4" />
              <h3 className="text-base font-medium mb-2">Gemini assistant</h3>
              <p className="text-sm text-muted">
                Chat with your tasks via Gemini — no Ollama required.
              </p>
            </BentoCard>
          </div>
        </section>

        <motion.section
          initial={{ opacity: 0 }}
          whileInView={{ opacity: 1 }}
          viewport={{ once: true }}
          className="mt-24 rounded-2xl border border-border bg-surface p-10 text-center"
        >
          <h2 className="text-2xl font-medium mb-3">Ready to recall?</h2>
          <p className="text-muted mb-8 max-w-md mx-auto text-sm">
            Start the Mac daemon, paste your API token, and connect from the web
            tracker.
          </p>
          <Link
            href="/app"
            className="inline-flex items-center gap-2 rounded-full bg-foreground px-6 py-3 font-mono text-sm text-background hover:opacity-90 transition-opacity"
          >
            Open tracker
            <ArrowRight className="h-4 w-4" />
          </Link>
        </motion.section>
      </main>

      <footer className="border-t border-border py-8 text-center font-mono text-xs text-muted">
        recall-hackathon · local-first · gemini-powered
      </footer>
    </div>
  );
}
