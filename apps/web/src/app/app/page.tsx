"use client";

import { useCallback, useEffect, useState } from "react";
import Link from "next/link";
import { motion, AnimatePresence } from "framer-motion";
import {
  ArrowLeft,
  Check,
  Inbox,
  LayoutGrid,
  Loader2,
  Sparkles,
  Target,
  X,
} from "lucide-react";
import {
  api,
  clearSession,
  getSession,
  setSession,
  Tasks,
  Projects,
  type Task,
  type Project,
} from "@/lib/api";
import { cn } from "@/lib/cn";

const STATUS_COLORS: Record<string, string> = {
  backlog: "#62666d",
  todo: "#8a8f98",
  inProgress: "#5e6ad2",
  done: "#27a644",
  canceled: "#62666d",
};

export default function AppPage() {
  const [connected, setConnected] = useState(false);
  const [loading, setLoading] = useState(true);
  const [token, setToken] = useState("");
  const [baseURL, setBaseURL] = useState("http://127.0.0.1:7878");
  const [error, setError] = useState("");
  const [route, setRoute] = useState<"board" | "inbox" | "focus">("board");
  const [tasks, setTasks] = useState<Task[]>([]);
  const [projects, setProjects] = useState<Project[]>([]);
  const [selectedProject, setSelectedProject] = useState<string | null>(null);

  const refresh = useCallback(async () => {
    const [t, p] = await Promise.all([
      Tasks.list({ includeNonActive: true }),
      Projects.list(),
    ]);
    setTasks(t);
    setProjects(p.filter((x) => !x.archivedAt));
  }, []);

  useEffect(() => {
    const session = getSession();
    if (!session) {
      setLoading(false);
      return;
    }
    api("/health", { baseURL: session.baseURL, token: session.token })
      .then(() => {
        setConnected(true);
        return refresh();
      })
      .catch(() => clearSession())
      .finally(() => setLoading(false));
  }, [refresh]);

  async function handleConnect(e: React.FormEvent) {
    e.preventDefault();
    setError("");
    try {
      await api("/health", { baseURL, token });
      setSession({ baseURL, token });
      setConnected(true);
      await refresh();
    } catch {
      setError("Could not connect. Is RecallDaemon running?");
    }
  }

  async function handleApprove(id: string) {
    await Tasks.approve(id);
    await refresh();
  }

  async function handleDismiss(id: string) {
    await Tasks.dismiss(id);
    await refresh();
  }

  async function toggleFocus(task: Task) {
    await Tasks.setFocus(task.id, !task.focused);
    await refresh();
  }

  const inboxTasks = tasks.filter((t) => t.reviewState === "proposed");
  const focusTasks = tasks.filter((t) => t.focused && t.reviewState === "active");
  const boardTasks = tasks.filter(
    (t) =>
      t.reviewState === "active" &&
      (!selectedProject || t.projectID === selectedProject)
  );

  if (loading) {
    return (
      <div className="flex min-h-screen items-center justify-center">
        <Loader2 className="h-6 w-6 animate-spin text-muted" />
      </div>
    );
  }

  if (!connected) {
    return (
      <div className="flex min-h-screen items-center justify-center px-6">
        <motion.div
          initial={{ opacity: 0, y: 12 }}
          animate={{ opacity: 1, y: 0 }}
          className="w-full max-w-md rounded-2xl border border-border bg-surface p-8"
        >
          <Link
            href="/"
            className="mb-6 inline-flex items-center gap-2 font-mono text-xs text-muted hover:text-foreground"
          >
            <ArrowLeft className="h-3 w-3" /> Back
          </Link>
          <div className="mb-6 flex items-center gap-2">
            <Sparkles className="h-5 w-5 text-accent" />
            <span className="font-mono text-sm">Connect to daemon</span>
          </div>
          <p className="mb-6 text-sm text-muted leading-relaxed">
            Run <code className="font-mono text-xs text-foreground">swift run RecallDaemon</code>{" "}
            and paste your API token from the console output.
          </p>
          <form onSubmit={handleConnect} className="space-y-3">
            <input
              type="password"
              placeholder="API token (rk_…)"
              value={token}
              onChange={(e) => setToken(e.target.value)}
              className="w-full rounded-lg border border-border bg-background px-4 py-3 font-mono text-sm outline-none focus:border-accent"
            />
            <input
              type="text"
              value={baseURL}
              onChange={(e) => setBaseURL(e.target.value)}
              className="w-full rounded-lg border border-border bg-background px-4 py-3 font-mono text-sm outline-none focus:border-accent"
            />
            <button
              type="submit"
              className="w-full rounded-lg bg-accent py-3 font-mono text-sm text-white hover:brightness-110 transition-all"
            >
              Connect
            </button>
          </form>
          {error && <p className="mt-4 text-sm text-red-400">{error}</p>}
        </motion.div>
      </div>
    );
  }

  return (
    <div className="flex min-h-screen">
      <aside className="w-56 shrink-0 border-r border-border bg-surface p-4 flex flex-col gap-1">
        <Link href="/" className="mb-6 flex items-center gap-2 px-2">
          <Sparkles className="h-4 w-4 text-accent" />
          <span className="font-mono text-xs">recall</span>
        </Link>
        {(
          [
            { id: "board" as const, label: "Board", icon: LayoutGrid, count: undefined },
            { id: "inbox" as const, label: "Inbox", icon: Inbox, count: inboxTasks.length },
            { id: "focus" as const, label: "Focus", icon: Target, count: focusTasks.length },
          ]
        ).map(({ id, label, icon: Icon, count }) => (
          <button
            key={id}
            onClick={() => setRoute(id)}
            className={cn(
              "flex items-center gap-2 rounded-lg px-3 py-2 font-mono text-xs transition-all",
              route === id
                ? "bg-accent-soft text-accent"
                : "text-muted hover:text-foreground hover:bg-surface-raised"
            )}
          >
            <Icon className="h-3.5 w-3.5" />
            {label}
            {count ? (
              <span className="ml-auto rounded-full bg-accent/20 px-1.5 text-[10px] text-accent">
                {count}
              </span>
            ) : null}
          </button>
        ))}
        <div className="mt-4 border-t border-border pt-4">
          <p className="px-3 mb-2 font-mono text-[10px] uppercase tracking-wider text-muted">
            Projects
          </p>
          <button
            onClick={() => setSelectedProject(null)}
            className={cn(
              "w-full text-left rounded-lg px-3 py-1.5 font-mono text-xs transition-all",
              !selectedProject ? "text-foreground" : "text-muted hover:text-foreground"
            )}
          >
            All projects
          </button>
          {projects.map((p) => (
            <button
              key={p.id}
              onClick={() => setSelectedProject(p.id)}
              className={cn(
                "w-full text-left flex items-center gap-2 rounded-lg px-3 py-1.5 font-mono text-xs transition-all",
                selectedProject === p.id ? "text-foreground" : "text-muted hover:text-foreground"
              )}
            >
              <span
                className="h-2 w-2 rounded-full shrink-0"
                style={{ background: p.colorHex }}
              />
              {p.name}
            </button>
          ))}
        </div>
      </aside>

      <main className="flex-1 p-6 overflow-auto">
        <AnimatePresence mode="wait">
          {route === "inbox" && (
            <motion.div
              key="inbox"
              initial={{ opacity: 0, x: 8 }}
              animate={{ opacity: 1, x: 0 }}
              exit={{ opacity: 0, x: -8 }}
            >
              <h1 className="mb-6 text-lg font-medium">Inbox</h1>
              {inboxTasks.length === 0 ? (
                <p className="text-sm text-muted">No proposed tasks.</p>
              ) : (
                <div className="space-y-2">
                  {inboxTasks.map((task) => (
                    <motion.div
                      key={task.id}
                      layout
                      className="flex items-center gap-3 rounded-xl border border-border bg-surface p-4"
                    >
                      <div className="flex-1">
                        <p className="text-sm font-medium">{task.title}</p>
                        {task.details && (
                          <p className="mt-1 text-xs text-muted line-clamp-2">{task.details}</p>
                        )}
                      </div>
                      <button
                        onClick={() => handleApprove(task.id)}
                        className="rounded-lg p-2 text-green-400 hover:bg-green-400/10 transition-colors"
                      >
                        <Check className="h-4 w-4" />
                      </button>
                      <button
                        onClick={() => handleDismiss(task.id)}
                        className="rounded-lg p-2 text-muted hover:bg-surface-raised transition-colors"
                      >
                        <X className="h-4 w-4" />
                      </button>
                    </motion.div>
                  ))}
                </div>
              )}
            </motion.div>
          )}

          {route === "focus" && (
            <motion.div
              key="focus"
              initial={{ opacity: 0, x: 8 }}
              animate={{ opacity: 1, x: 0 }}
              exit={{ opacity: 0, x: -8 }}
            >
              <h1 className="mb-6 text-lg font-medium">Focus</h1>
              <div className="grid gap-4 sm:grid-cols-3">
                {focusTasks.map((task, i) => (
                  <motion.div
                    key={task.id}
                    initial={{ opacity: 0, y: 12 }}
                    animate={{ opacity: 1, y: 0 }}
                    transition={{ delay: i * 0.05 }}
                    className="rounded-xl border border-accent/30 bg-accent-soft p-5"
                  >
                    <p className="text-sm font-medium">{task.title}</p>
                    <button
                      onClick={() => toggleFocus(task)}
                      className="mt-4 font-mono text-[10px] text-muted hover:text-foreground"
                    >
                      Remove focus
                    </button>
                  </motion.div>
                ))}
              </div>
              {focusTasks.length === 0 && (
                <p className="text-sm text-muted">Pin up to 3 tasks from the board.</p>
              )}
            </motion.div>
          )}

          {route === "board" && (
            <motion.div
              key="board"
              initial={{ opacity: 0, x: 8 }}
              animate={{ opacity: 1, x: 0 }}
              exit={{ opacity: 0, x: -8 }}
            >
              <h1 className="mb-6 text-lg font-medium">Board</h1>
              <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
                {["backlog", "todo", "inProgress", "done"].map((status) => (
                  <div key={status} className="rounded-xl border border-border bg-surface p-3">
                    <p
                      className="mb-3 font-mono text-[10px] uppercase tracking-wider"
                      style={{ color: STATUS_COLORS[status] }}
                    >
                      {status}
                    </p>
                    <div className="space-y-2">
                      {boardTasks
                        .filter((t) => t.status === status)
                        .map((task) => (
                          <motion.div
                            key={task.id}
                            layout
                            whileHover={{ scale: 1.02 }}
                            className="rounded-lg border border-border bg-background p-3 cursor-default"
                          >
                            <p className="text-xs font-medium">{task.title}</p>
                            <button
                              onClick={() => toggleFocus(task)}
                              className="mt-2 font-mono text-[10px] text-muted hover:text-accent"
                            >
                              {task.focused ? "Focused" : "Focus"}
                            </button>
                          </motion.div>
                        ))}
                    </div>
                  </div>
                ))}
              </div>
            </motion.div>
          )}
        </AnimatePresence>
      </main>
    </div>
  );
}
