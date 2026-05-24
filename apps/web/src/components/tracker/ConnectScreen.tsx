"use client";

import Link from "next/link";
import { motion } from "framer-motion";
import { ArrowLeft, Github, Loader2, Sparkles } from "lucide-react";
import { useState } from "react";
import { useApp } from "./AppProvider";

const GITHUB_URL = "https://github.com/Clupai8o0/recall-hackathon";

export function ConnectScreen() {
  const { connect } = useApp();
  const [token, setToken] = useState("");
  const [baseURL, setBaseURL] = useState("http://127.0.0.1:7878");
  const [error, setError] = useState("");
  const [submitting, setSubmitting] = useState(false);

  async function handleConnect(e: React.FormEvent) {
    e.preventDefault();
    setError("");
    setSubmitting(true);
    try {
      await connect(token.trim(), baseURL.trim().replace(/\/$/, ""));
    } catch {
      setError("Could not connect. Is RecallDaemon running locally?");
    } finally {
      setSubmitting(false);
    }
  }

  return (
    <div className="relative flex min-h-screen items-center justify-center px-6 bg-[var(--color-canvas)] overflow-hidden">
      <div className="glow-blue h-[600px] opacity-70" />

      <motion.div
        initial={{ opacity: 0, y: 16 }}
        animate={{ opacity: 1, y: 0 }}
        transition={{ duration: 0.4 }}
        className="relative w-full max-w-md"
      >
        <Link
          href="/"
          className="mb-6 inline-flex items-center gap-2 text-[13px] text-[var(--color-charcoal)] hover:text-[var(--color-ink)] transition-colors"
        >
          <ArrowLeft className="h-3.5 w-3.5" /> Back to home
        </Link>

        <div className="card p-8">
          <div className="mb-6 flex items-center gap-2">
            <div className="flex h-7 w-7 items-center justify-center rounded-md border border-[var(--color-hairline-strong)] bg-[var(--color-surface-elevated)]">
              <Sparkles className="h-3.5 w-3.5 text-[var(--color-ink)]" />
            </div>
            <span className="font-mono text-[13px] text-[var(--color-ink)]">
              Connect to daemon
            </span>
          </div>

          <p className="mb-6 text-[14px] leading-[1.55] text-[var(--color-body)]">
            Run{" "}
            <code className="font-mono text-[12px] text-[var(--color-ink)] bg-[var(--color-surface-deep)] border border-[var(--color-hairline)] rounded px-1.5 py-0.5">
              swift run RecallDaemon
            </code>{" "}
            on your Mac, then paste the API token printed to the console.
          </p>

          <form onSubmit={handleConnect} className="space-y-3">
            <div>
              <label className="block text-[11px] uppercase tracking-[0.18em] text-[var(--color-mute)] mb-2">
                API token
              </label>
              <input
                type="password"
                placeholder="rk_…"
                value={token}
                onChange={(e) => setToken(e.target.value)}
                className="input-field font-mono"
                required
              />
            </div>
            <div>
              <label className="block text-[11px] uppercase tracking-[0.18em] text-[var(--color-mute)] mb-2">
                Daemon URL
              </label>
              <input
                type="text"
                value={baseURL}
                onChange={(e) => setBaseURL(e.target.value)}
                className="input-field font-mono"
              />
            </div>
            <button
              type="submit"
              disabled={submitting}
              className="btn btn-primary w-full h-11 text-[14px] mt-2 disabled:opacity-60"
            >
              {submitting ? (
                <Loader2 className="h-4 w-4 animate-spin" />
              ) : (
                "Connect"
              )}
            </button>
          </form>

          {error && (
            <p className="mt-4 text-[13px] text-[var(--color-accent-red)]">
              {error}
            </p>
          )}

          <div className="mt-6 pt-6 border-t border-[var(--color-hairline)]">
            <a
              href={GITHUB_URL}
              target="_blank"
              rel="noreferrer"
              className="inline-flex items-center gap-2 text-[12px] text-[var(--color-charcoal)] hover:text-[var(--color-ink)] transition-colors"
            >
              <Github className="h-3.5 w-3.5" />
              Don&apos;t have the daemon yet? Clone on GitHub
            </a>
          </div>
        </div>
      </motion.div>
    </div>
  );
}
