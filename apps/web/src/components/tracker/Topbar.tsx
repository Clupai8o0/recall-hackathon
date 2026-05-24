"use client";

import { Terminal } from "lucide-react";
import { MAX_FOCUS } from "@/lib/tracker-constants";
import { cn } from "@/lib/cn";
import { useApp } from "./AppProvider";

function routeTitle(route: ReturnType<typeof useApp>["route"], projects: ReturnType<typeof useApp>["projects"]) {
  switch (route.kind) {
    case "all-tasks":
      return "All tasks";
    case "focus":
      return "Focus";
    case "memory":
      return "Memory";
    case "inbox":
      return "Inbox";
    case "stats":
      return "Dashboard";
    case "archive":
      return "Archive";
    case "project": {
      const p = projects.find((x) => x.id === route.id);
      return p?.name ?? "Project";
    }
    default:
      return "";
  }
}

function routeSummary(
  route: ReturnType<typeof useApp>["route"],
  tasks: ReturnType<typeof useApp>["tasks"],
  projects: ReturnType<typeof useApp>["projects"],
  inboxCount: number,
  focusCount: number
) {
  if (route.kind === "project") {
    const active = tasks.filter(
      (t) => t.projectID === route.id && t.reviewState === "active"
    );
    const done = active.filter((t) => t.status === "done").length;
    return `${active.length} task${active.length === 1 ? "" : "s"} · ${done} done`;
  }
  if (route.kind === "all-tasks") {
    const active = tasks.filter((t) => t.reviewState === "active").length;
    return `${active} active`;
  }
  if (route.kind === "inbox") return `${inboxCount} pending review`;
  if (route.kind === "focus") return `${focusCount} / ${MAX_FOCUS}`;
  if (route.kind === "archive") {
    const archived = projects.filter((p) => p.archivedAt).length;
    return `${archived} archived`;
  }
  return "";
}

export function Topbar() {
  const {
    route,
    tasks,
    projects,
    inboxTasks,
    focusTasks,
    mainView,
    setMainView,
    baseURL,
  } = useApp();

  const project =
    route.kind === "project"
      ? projects.find((p) => p.id === route.id)
      : undefined;

  return (
    <header className="border-b border-[var(--color-hairline)] px-8 py-5">
      <div className="flex items-center justify-between gap-4">
        <div className="flex items-center gap-3 min-w-0">
          {project && (
            <span
              className="h-2.5 w-2.5 rounded-full shrink-0"
              style={{ background: project.colorHex }}
            />
          )}
          <h1 className="font-display text-[28px] text-[var(--color-ink)] truncate">
            {routeTitle(route, projects)}
          </h1>
          <span className="pill text-[11px] shrink-0">
            {routeSummary(
              route,
              tasks,
              projects,
              inboxTasks.length,
              focusTasks.length
            )}
          </span>
        </div>

        <div className="flex items-center gap-3 shrink-0">
          {route.kind === "project" && (
            <div className="flex items-center rounded-md border border-[var(--color-hairline-strong)] overflow-hidden">
              {(
                [
                  ["board", "Board"],
                  ["list", "List"],
                ] as const
              ).map(([view, label]) => (
                <button
                  key={view}
                  onClick={() => setMainView(view)}
                  className={cn(
                    "px-3 py-1.5 text-[12px] transition-colors",
                    mainView === view
                      ? "bg-[var(--color-surface-elevated)] text-[var(--color-ink)]"
                      : "text-[var(--color-charcoal)] hover:text-[var(--color-ink)]"
                  )}
                >
                  {label}
                </button>
              ))}
            </div>
          )}
          <div className="hidden sm:flex items-center gap-2 text-[12px] text-[var(--color-mute)]">
            <Terminal className="h-3.5 w-3.5" />
            <span className="font-mono">{baseURL}</span>
          </div>
        </div>
      </div>
    </header>
  );
}
