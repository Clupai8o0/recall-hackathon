"use client";

import Link from "next/link";
import {
  Archive,
  BarChart3,
  Brain,
  Github,
  Inbox,
  LayoutGrid,
  LogOut,
  Settings,
  Tag,
  Target,
} from "lucide-react";
import { Projects } from "@/lib/api";
import { PROJECT_COLORS } from "@/lib/tracker-constants";
import { cn } from "@/lib/cn";
import { useApp } from "./AppProvider";

const GITHUB_URL = "https://github.com/Clupai8o0/recall-hackathon";

const WORKSPACE_NAV = [
  { kind: "all-tasks" as const, label: "All tasks", icon: LayoutGrid },
  { kind: "focus" as const, label: "Focus", icon: Target },
  { kind: "memory" as const, label: "Memory", icon: Brain },
  { kind: "inbox" as const, label: "Inbox", icon: Inbox },
  { kind: "stats" as const, label: "Dashboard", icon: BarChart3 },
  { kind: "archive" as const, label: "Archive", icon: Archive },
];

export function Sidebar() {
  const {
    route,
    setRoute,
    setMainView,
    inboxTasks,
    focusTasks,
    activeProjects,
    tasks,
    disconnect,
    refresh,
    setShowSettings,
  } = useApp();

  async function createProject() {
    try {
      const project = await Projects.create({
        name: `Project ${activeProjects.length + 1}`,
        colorHex: PROJECT_COLORS[activeProjects.length % PROJECT_COLORS.length],
      });
      await refresh();
      setRoute({ kind: "project", id: project.id });
      setMainView("board");
    } catch {
      /* ignore */
    }
  }

  return (
    <aside className="w-[244px] shrink-0 border-r border-[var(--color-hairline)] bg-[var(--color-surface-card)] flex flex-col min-h-0 overflow-y-auto">
      <Link href="/" className="flex items-center gap-2.5 px-4 py-3.5">
        <div className="flex h-6 w-6 items-center justify-center rounded-md bg-[var(--color-accent-blue)] text-[var(--color-canvas)] text-[12px] font-semibold">
          R
        </div>
        <span className="text-[13px] font-semibold text-[var(--color-ink)]">
          Recall
        </span>
      </Link>

      <nav className="px-2 pb-2">
        <p className="px-2.5 pt-2 pb-1 font-mono text-[10px] uppercase tracking-[0.18em] text-[var(--color-mute)]">
          Workspace
        </p>
        {WORKSPACE_NAV.map(({ kind, label, icon: Icon }) => {
          const isActive = route.kind === kind;
          const badge =
            kind === "inbox"
              ? inboxTasks.length
              : kind === "focus"
                ? focusTasks.length
                : undefined;
          return (
            <button
              key={kind}
              onClick={() => setRoute({ kind })}
              className={cn(
                "w-full flex items-center gap-2 rounded-md px-2.5 py-2 text-[13px] transition-colors",
                isActive
                  ? "bg-[var(--color-surface-elevated)] text-[var(--color-ink)]"
                  : "text-[var(--color-charcoal)] hover:text-[var(--color-ink)] hover:bg-[var(--color-surface-elevated)]/60"
              )}
            >
              <Icon className="h-3.5 w-3.5 shrink-0" />
              <span className="flex-1 text-left">{label}</span>
              {badge ? (
                <span className="inline-flex h-5 min-w-[20px] items-center justify-center rounded-full bg-[var(--color-surface-deep)] border border-[var(--color-hairline-strong)] px-1.5 text-[10px] text-[var(--color-ink)]">
                  {badge}
                </span>
              ) : null}
            </button>
          );
        })}
      </nav>

      <nav className="px-2 pb-2 border-t border-[var(--color-hairline)] mt-1">
        <div className="flex items-center justify-between px-2.5 pt-3 pb-1">
          <p className="font-mono text-[10px] uppercase tracking-[0.18em] text-[var(--color-mute)]">
            Projects
          </p>
          <button
            onClick={createProject}
            title="New project"
            className="text-[16px] leading-none text-[var(--color-mute)] hover:text-[var(--color-ink)] px-1 rounded"
          >
            +
          </button>
        </div>
        {activeProjects.length === 0 ? (
          <p className="px-2.5 py-2 text-[12px] text-[var(--color-mute)]">
            No projects yet
          </p>
        ) : (
          activeProjects.map((p) => {
            const isActive = route.kind === "project" && route.id === p.id;
            const count = tasks.filter(
              (t) => t.projectID === p.id && t.reviewState === "active"
            ).length;
            return (
              <button
                key={p.id}
                onClick={() => {
                  setRoute({ kind: "project", id: p.id });
                  setMainView("board");
                }}
                className={cn(
                  "w-full flex items-center gap-2 rounded-md px-2.5 py-1.5 text-[13px] transition-colors",
                  isActive
                    ? "bg-[var(--color-surface-elevated)] text-[var(--color-ink)]"
                    : "text-[var(--color-charcoal)] hover:text-[var(--color-ink)] hover:bg-[var(--color-surface-elevated)]/60"
                )}
              >
                <span
                  className="h-2 w-2 rounded-full shrink-0"
                  style={{ background: p.colorHex }}
                />
                <span className="flex-1 text-left truncate">{p.name}</span>
                {count > 0 ? (
                  <span className="text-[10px] text-[var(--color-mute)]">
                    {count}
                  </span>
                ) : null}
              </button>
            );
          })
        )}
      </nav>

      <div className="mt-auto border-t border-[var(--color-hairline)] p-2 flex flex-col gap-0.5">
        <div className="px-2.5 py-2 flex items-center gap-2 text-[11px] text-[var(--color-charcoal)]">
          <span className="status-dot" /> Connected
        </div>
        <button
          onClick={() => setShowSettings(true)}
          className="flex items-center gap-2 rounded-md px-2.5 py-2 text-[12px] text-[var(--color-charcoal)] hover:text-[var(--color-ink)] hover:bg-[var(--color-surface-elevated)]/60 transition-colors"
        >
          <Settings className="h-3.5 w-3.5" /> Settings
        </button>
        <button
          className="flex items-center gap-2 rounded-md px-2.5 py-2 text-[12px] text-[var(--color-charcoal)] opacity-50 cursor-not-allowed"
          title="Coming soon"
        >
          <Tag className="h-3.5 w-3.5" /> Labels
        </button>
        <a
          href={GITHUB_URL}
          target="_blank"
          rel="noreferrer"
          className="flex items-center gap-2 rounded-md px-2.5 py-2 text-[12px] text-[var(--color-charcoal)] hover:text-[var(--color-ink)] hover:bg-[var(--color-surface-elevated)]/60 transition-colors"
        >
          <Github className="h-3.5 w-3.5" /> GitHub
        </a>
        <button
          onClick={disconnect}
          className="flex items-center gap-2 rounded-md px-2.5 py-2 text-[12px] text-[var(--color-charcoal)] hover:text-[var(--color-accent-red)] hover:bg-[var(--color-surface-elevated)]/60 transition-colors"
        >
          <LogOut className="h-3.5 w-3.5" /> Sign out
        </button>
      </div>
    </aside>
  );
}
