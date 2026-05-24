"use client";

import { useEffect, useState } from "react";
import { Loader2, X } from "lucide-react";
import { Settings as SettingsAPI, type DaemonSettings } from "@/lib/api";
import { GEMINI_MODEL_PRESETS } from "@/lib/tracker-constants";
import { cn } from "@/lib/cn";
import { useApp } from "./AppProvider";

export function SettingsModal() {
  const { showSettings, setShowSettings } = useApp();
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  const [message, setMessage] = useState("");
  const [daemon, setDaemon] = useState<DaemonSettings | null>(null);
  const [cloudModel, setCloudModel] = useState("gemini-2.5-flash-lite");
  const [apiKey, setApiKey] = useState("");

  useEffect(() => {
    if (!showSettings) return;
    setLoading(true);
    setError("");
    setMessage("");
    SettingsAPI.get()
      .then((data) => {
        setDaemon(data);
        setCloudModel(data.cloudModel || "gemini-2.5-flash-lite");
      })
      .catch((err) => setError(err.message))
      .finally(() => setLoading(false));
  }, [showSettings]);

  if (!showSettings) return null;

  async function saveKey() {
    const key = apiKey.trim();
    if (!key) return;
    setSaving(true);
    setError("");
    try {
      const data = await SettingsAPI.update({ cloudApiKey: key });
      setDaemon(data);
      setApiKey("");
      setMessage("API key saved to Keychain");
    } catch (err) {
      setError(err instanceof Error ? err.message : "Failed to save key");
    } finally {
      setSaving(false);
    }
  }

  async function clearKey() {
    setSaving(true);
    setError("");
    try {
      const data = await SettingsAPI.update({ cloudApiKey: "" });
      setDaemon(data);
      setMessage("API key cleared");
    } catch (err) {
      setError(err instanceof Error ? err.message : "Failed to clear key");
    } finally {
      setSaving(false);
    }
  }

  async function updateModel(model: string) {
    setCloudModel(model);
    setSaving(true);
    setError("");
    try {
      const data = await SettingsAPI.update({ cloudModel: model });
      setDaemon(data);
      setMessage("Cloud model updated");
    } catch (err) {
      setError(err instanceof Error ? err.message : "Failed to update model");
    } finally {
      setSaving(false);
    }
  }

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center p-4">
      <button
        className="absolute inset-0 bg-black/70"
        onClick={() => setShowSettings(false)}
        aria-label="Close settings"
      />
      <div className="relative w-full max-w-lg card p-0 overflow-hidden max-h-[90vh] flex flex-col">
        <div className="flex items-center justify-between px-6 py-4 border-b border-[var(--color-hairline)]">
          <h2 className="text-[18px] font-medium text-[var(--color-ink)]">
            Settings
          </h2>
          <button
            onClick={() => setShowSettings(false)}
            className="rounded-md p-1.5 text-[var(--color-mute)] hover:text-[var(--color-ink)] hover:bg-[var(--color-surface-elevated)]"
          >
            <X className="h-4 w-4" />
          </button>
        </div>

        <div className="overflow-y-auto px-6 py-5 space-y-6">
          {loading ? (
            <div className="flex justify-center py-8">
              <Loader2 className="h-5 w-5 animate-spin text-[var(--color-mute)]" />
            </div>
          ) : (
            <>
              <section>
                <p className="font-mono text-[10px] uppercase tracking-[0.18em] text-[var(--color-mute)] mb-3">
                  Gemini / Cloud capture
                </p>
                <p className="text-[13px] text-[var(--color-charcoal)] mb-4 leading-relaxed">
                  The daemon uses Gemini to extract tasks from screen captures.
                  Get a key at{" "}
                  <code className="font-mono text-[12px] text-[var(--color-ink)]">
                    aistudio.google.com/apikey
                  </code>
                  . Stored in macOS Keychain — never returned by the API.
                </p>

                <div className="space-y-3">
                  <div>
                    <label className="block text-[11px] uppercase tracking-[0.18em] text-[var(--color-mute)] mb-2">
                      Cloud model
                    </label>
                    <select
                      value={cloudModel}
                      onChange={(e) => updateModel(e.target.value)}
                      disabled={saving}
                      className="input-field"
                    >
                      {GEMINI_MODEL_PRESETS.map((m) => (
                        <option key={m} value={m}>
                          {m}
                        </option>
                      ))}
                      {daemon?.cloudModel &&
                        !GEMINI_MODEL_PRESETS.includes(daemon.cloudModel) && (
                          <option value={daemon.cloudModel}>
                            {daemon.cloudModel}
                          </option>
                        )}
                    </select>
                  </div>

                  <div>
                    <div className="flex items-center justify-between mb-2">
                      <label className="text-[11px] uppercase tracking-[0.18em] text-[var(--color-mute)]">
                        API key
                      </label>
                      <span
                        className={cn(
                          "text-[11px]",
                          daemon?.cloudKeyPresent
                            ? "text-[var(--color-accent-green)]"
                            : "text-[var(--color-mute)]"
                        )}
                      >
                        {daemon?.cloudKeyPresent
                          ? "• stored in Keychain"
                          : "no key stored"}
                      </span>
                    </div>
                    <div className="flex gap-2">
                      <input
                        type="password"
                        value={apiKey}
                        onChange={(e) => setApiKey(e.target.value)}
                        placeholder={
                          daemon?.cloudKeyPresent
                            ? "•••••••• (replace)"
                            : "Paste your Gemini API key"
                        }
                        className="input-field flex-1 font-mono"
                        autoComplete="off"
                      />
                      <button
                        onClick={saveKey}
                        disabled={saving || !apiKey.trim()}
                        className="btn btn-primary shrink-0 disabled:opacity-50"
                      >
                        Save
                      </button>
                      {daemon?.cloudKeyPresent && (
                        <button
                          onClick={clearKey}
                          disabled={saving}
                          className="btn btn-outline shrink-0 text-[var(--color-accent-red)] disabled:opacity-50"
                        >
                          Clear
                        </button>
                      )}
                    </div>
                  </div>
                </div>
              </section>

              {daemon && (
                <section className="pt-4 border-t border-[var(--color-hairline)]">
                  <p className="font-mono text-[10px] uppercase tracking-[0.18em] text-[var(--color-mute)] mb-3">
                    Daemon status
                  </p>
                  <dl className="grid grid-cols-2 gap-3 text-[13px]">
                    <div>
                      <dt className="text-[var(--color-mute)]">Extractor</dt>
                      <dd className="text-[var(--color-ink)] font-mono text-[12px]">
                        {daemon.extractorModelName}
                      </dd>
                    </div>
                    <div>
                      <dt className="text-[var(--color-mute)]">Cloud enabled</dt>
                      <dd className="text-[var(--color-ink)]">
                        {daemon.cloudCaptureEnabled ? "Yes" : "No"}
                      </dd>
                    </div>
                  </dl>
                </section>
              )}
            </>
          )}

          {error && (
            <p className="text-[13px] text-[var(--color-accent-red)]">{error}</p>
          )}
          {message && (
            <p className="text-[13px] text-[var(--color-accent-green)]">
              {message}
            </p>
          )}
        </div>

        <div className="px-6 py-4 border-t border-[var(--color-hairline)] flex justify-end">
          <button
            onClick={() => setShowSettings(false)}
            className="btn btn-ghost"
          >
            Done
          </button>
        </div>
      </div>
    </div>
  );
}
