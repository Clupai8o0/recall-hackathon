"use client";

import { useEffect, useState } from "react";
import { Brain, Loader2, RefreshCw } from "lucide-react";
import { Memory } from "@/lib/api";
import { EmptyState } from "../EmptyState";

export function MemoryView() {
  const [loading, setLoading] = useState(true);
  const [rebuilding, setRebuilding] = useState(false);
  const [error, setError] = useState("");
  const [profile, setProfile] = useState("");
  const [facts, setFacts] = useState<
    { id: string; category: string; text: string }[]
  >([]);

  async function load() {
    setLoading(true);
    setError("");
    try {
      const [p, f] = await Promise.all([
        Memory.getProfile(),
        Memory.getFacts(),
      ]);
      setProfile(p.markdown ?? "");
      setFacts(f.facts ?? []);
    } catch (err) {
      setError(err instanceof Error ? err.message : "Failed to load memory");
    } finally {
      setLoading(false);
    }
  }

  async function rebuild() {
    setRebuilding(true);
    setError("");
    try {
      await Memory.rebuild();
      await load();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Rebuild failed");
    } finally {
      setRebuilding(false);
    }
  }

  useEffect(() => {
    load();
  }, []);

  if (loading) {
    return (
      <div className="flex justify-center py-16">
        <Loader2 className="h-5 w-5 animate-spin text-[var(--color-mute)]" />
      </div>
    );
  }

  if (error && !profile && facts.length === 0) {
    return (
      <EmptyState
        icon={Brain}
        title="Memory unavailable"
        body={error}
      />
    );
  }

  return (
    <div className="max-w-3xl space-y-6">
      <div className="flex items-center justify-between">
        <p className="text-[13px] text-[var(--color-charcoal)]">
          {facts.length} fact{facts.length === 1 ? "" : "s"} stored locally
        </p>
        <button
          onClick={rebuild}
          disabled={rebuilding}
          className="btn btn-ghost text-[13px] disabled:opacity-50"
        >
          {rebuilding ? (
            <Loader2 className="h-3.5 w-3.5 animate-spin" />
          ) : (
            <RefreshCw className="h-3.5 w-3.5" />
          )}
          Rebuild profile
        </button>
      </div>

      {profile && (
        <section className="card p-5">
          <h3 className="font-mono text-[10px] uppercase tracking-[0.18em] text-[var(--color-mute)] mb-3">
            Profile
          </h3>
          <pre className="text-[13px] text-[var(--color-body)] whitespace-pre-wrap font-sans leading-relaxed">
            {profile}
          </pre>
        </section>
      )}

      {facts.length > 0 && (
        <section className="space-y-2">
          <h3 className="font-mono text-[10px] uppercase tracking-[0.18em] text-[var(--color-mute)] px-1">
            Facts
          </h3>
          {facts.map((fact) => (
            <div key={fact.id} className="card px-4 py-3">
              <span className="text-[10px] uppercase tracking-[0.15em] text-[var(--color-accent-blue)]">
                {fact.category}
              </span>
              <p className="text-[14px] text-[var(--color-ink)] mt-1">
                {fact.text}
              </p>
            </div>
          ))}
        </section>
      )}

      {!profile && facts.length === 0 && (
        <EmptyState
          icon={Brain}
          title="No memory yet"
          body="As the daemon observes your activity, it will build a local memory profile. Configure your Gemini API key in Settings first."
        />
      )}

      {error && (
        <p className="text-[13px] text-[var(--color-accent-red)]">{error}</p>
      )}
    </div>
  );
}
