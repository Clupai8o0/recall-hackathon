"use client";

import { motion } from "framer-motion";
import { Check, Target, X } from "lucide-react";
import { Tasks } from "@/lib/api";
import { STATUS_DOT, STATUS_LABEL, STATUS_ORDER } from "@/lib/tracker-constants";
import { cn } from "@/lib/cn";
import { useApp } from "./AppProvider";
import { EmptyState } from "./EmptyState";
import {
  Archive,
  BarChart3,
  Inbox,
  LayoutGrid,
} from "lucide-react";
import { MemoryView } from "./views/MemoryView";

export function MainContent() {
  const { route, mainView, tasks, projects, refresh, inboxTasks, focusTasks } =
    useApp();

  async function approve(id: string) {
    await Tasks.approve(id);
    await refresh();
  }

  async function dismiss(id: string) {
    await Tasks.dismiss(id);
    await refresh();
  }

  async function toggleFocus(id: string, focused: boolean) {
    await Tasks.setFocus(id, !focused);
    await refresh();
  }

  if (route.kind === "inbox") {
    return (
      <InboxContent
        tasks={inboxTasks}
        onApprove={approve}
        onDismiss={dismiss}
      />
    );
  }

  if (route.kind === "focus") {
    return (
      <FocusContent tasks={focusTasks} onToggleFocus={toggleFocus} />
    );
  }

  if (route.kind === "memory") {
    return <MemoryView />;
  }

  if (route.kind === "stats") {
    return (
      <EmptyState
        icon={BarChart3}
        title="Dashboard"
        body="Task stats and activity charts will appear here. Use the board and inbox for now."
      />
    );
  }

  if (route.kind === "archive") {
    const archived = projects.filter((p) => p.archivedAt);
    return archived.length === 0 ? (
      <EmptyState
        icon={Archive}
        title="No archived projects"
        body="Archived projects show up here. Archive a project from its context menu in the native app."
      />
    ) : (
      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3 max-w-4xl">
        {archived.map((p) => (
          <div key={p.id} className="card p-4">
            <div className="flex items-center gap-2 mb-2">
              <span
                className="h-2 w-2 rounded-full"
                style={{ background: p.colorHex }}
              />
              <span className="text-[14px] font-medium text-[var(--color-ink)]">
                {p.name}
              </span>
            </div>
            <p className="text-[12px] text-[var(--color-mute)]">Archived</p>
          </div>
        ))}
      </div>
    );
  }

  if (route.kind === "project") {
    const boardTasks = tasks.filter(
      (t) =>
        t.projectID === route.id && t.reviewState === "active"
    );
    if (mainView === "list") {
      return (
        <ListContent tasks={boardTasks} onToggleFocus={toggleFocus} />
      );
    }
    return (
      <BoardContent tasks={boardTasks} onToggleFocus={toggleFocus} />
    );
  }

  // all-tasks
  const allActive = tasks.filter((t) => t.reviewState === "active");
  return (
    <BoardContent tasks={allActive} onToggleFocus={toggleFocus} showProject />
  );
}

function InboxContent({
  tasks,
  onApprove,
  onDismiss,
}: {
  tasks: ReturnType<typeof useApp>["inboxTasks"];
  onApprove: (id: string) => void;
  onDismiss: (id: string) => void;
}) {
  if (tasks.length === 0) {
    return (
      <EmptyState
        icon={Inbox}
        title="Nothing proposed"
        body="The daemon will surface candidate tasks here as it observes your screen."
      />
    );
  }
  return (
    <div className="space-y-2 max-w-3xl">
      {tasks.map((task) => (
        <motion.div
          key={task.id}
          layout
          className="card flex items-center gap-3 p-4 hover:border-[rgba(255,255,255,0.22)] transition-colors"
        >
          <div className="flex-1 min-w-0">
            <p className="text-[14px] font-medium text-[var(--color-ink)] truncate">
              {task.title}
            </p>
            {task.details && (
              <p className="mt-1 text-[12px] text-[var(--color-charcoal)] line-clamp-2">
                {task.details}
              </p>
            )}
          </div>
          <button
            onClick={() => onApprove(task.id)}
            className="rounded-md p-2 text-[var(--color-accent-green)] hover:bg-[rgba(17,255,153,0.08)] transition-colors"
            aria-label="Approve"
          >
            <Check className="h-4 w-4" />
          </button>
          <button
            onClick={() => onDismiss(task.id)}
            className="rounded-md p-2 text-[var(--color-mute)] hover:text-[var(--color-accent-red)] hover:bg-[rgba(255,32,71,0.08)] transition-colors"
            aria-label="Dismiss"
          >
            <X className="h-4 w-4" />
          </button>
        </motion.div>
      ))}
    </div>
  );
}

function FocusContent({
  tasks,
  onToggleFocus,
}: {
  tasks: ReturnType<typeof useApp>["focusTasks"];
  onToggleFocus: (id: string, focused: boolean) => void;
}) {
  if (tasks.length === 0) {
    return (
      <EmptyState
        icon={Target}
        title="No focused tasks"
        body="Pin up to three tasks from the board to see them here."
      />
    );
  }
  return (
    <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
      {tasks.map((task, i) => (
        <motion.div
          key={task.id}
          initial={{ opacity: 0, y: 12 }}
          animate={{ opacity: 1, y: 0 }}
          transition={{ delay: i * 0.05 }}
          className="relative overflow-hidden card p-5"
        >
          <div className="absolute -top-12 -right-12 h-32 w-32 rounded-full bg-[var(--color-accent-orange-glow)] blur-2xl" />
          <div className="relative">
            <div className="flex items-center gap-2 mb-3 text-[11px] text-[var(--color-accent-orange)] uppercase tracking-[0.15em]">
              <Target className="h-3 w-3" /> Focused
            </div>
            <p className="text-[15px] font-medium text-[var(--color-ink)] leading-snug">
              {task.title}
            </p>
            <button
              onClick={() => onToggleFocus(task.id, task.focused)}
              className="mt-5 font-mono text-[11px] text-[var(--color-charcoal)] hover:text-[var(--color-ink)] transition-colors"
            >
              Remove focus →
            </button>
          </div>
        </motion.div>
      ))}
    </div>
  );
}

function BoardContent({
  tasks,
  onToggleFocus,
  showProject,
}: {
  tasks: ReturnType<typeof useApp>["tasks"];
  onToggleFocus: (id: string, focused: boolean) => void;
  showProject?: boolean;
}) {
  const { projects } = useApp();

  if (tasks.length === 0) {
    return (
      <EmptyState
        icon={LayoutGrid}
        title="Board is empty"
        body="Approve proposed tasks from the Inbox, or create a project and add tasks."
      />
    );
  }

  return (
    <div className="flex gap-3 overflow-x-auto pb-2 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden">
      {STATUS_ORDER.filter((s) => s !== "canceled").map((status) => {
        const col = tasks.filter((t) => t.status === status);
        return (
          <div
            key={status}
            className="w-[272px] shrink-0 rounded-lg border border-[var(--color-hairline)] bg-[var(--color-surface-card)]/40 p-3"
          >
            <div className="mb-3 flex items-center justify-between px-1">
              <div className="flex items-center gap-2">
                <span
                  className="h-2 w-2 rounded-full"
                  style={{ background: STATUS_DOT[status] }}
                />
                <span className="font-mono text-[11px] uppercase tracking-[0.15em] text-[var(--color-charcoal)]">
                  {STATUS_LABEL[status]}
                </span>
              </div>
              <span className="text-[11px] text-[var(--color-mute)]">
                {col.length}
              </span>
            </div>
            <div className="space-y-2">
              {col.map((task) => {
                const project = showProject
                  ? projects.find((p) => p.id === task.projectID)
                  : null;
                return (
                  <motion.div
                    key={task.id}
                    layout
                    className={cn(
                      "rounded-md border bg-[var(--color-canvas)] p-3 transition-colors",
                      task.focused
                        ? "border-[var(--color-accent-orange)]/40"
                        : "border-[var(--color-hairline-strong)] hover:border-[rgba(255,255,255,0.22)]"
                    )}
                  >
                    {project && (
                      <div className="flex items-center gap-1.5 mb-1.5">
                        <span
                          className="h-1.5 w-1.5 rounded-full"
                          style={{ background: project.colorHex }}
                        />
                        <span className="text-[10px] text-[var(--color-mute)] truncate">
                          {project.name}
                        </span>
                      </div>
                    )}
                    <p className="text-[13px] font-medium text-[var(--color-ink)] leading-snug">
                      {task.title}
                    </p>
                    <button
                      onClick={() => onToggleFocus(task.id, task.focused)}
                      className={cn(
                        "mt-2 font-mono text-[10px] transition-colors",
                        task.focused
                          ? "text-[var(--color-accent-orange)]"
                          : "text-[var(--color-mute)] hover:text-[var(--color-ink)]"
                      )}
                    >
                      {task.focused ? "★ Focused" : "Focus"}
                    </button>
                  </motion.div>
                );
              })}
            </div>
          </div>
        );
      })}
    </div>
  );
}

function ListContent({
  tasks,
  onToggleFocus,
}: {
  tasks: ReturnType<typeof useApp>["tasks"];
  onToggleFocus: (id: string, focused: boolean) => void;
}) {
  if (tasks.length === 0) {
    return (
      <EmptyState
        icon={LayoutGrid}
        title="No tasks"
        body="Create or approve tasks to populate this list."
      />
    );
  }

  return (
    <div className="card divide-y divide-[var(--color-hairline)] max-w-3xl">
      {tasks.map((task) => (
        <div
          key={task.id}
          className="flex items-center gap-3 px-4 py-3 hover:bg-[var(--color-surface-elevated)]/40 transition-colors"
        >
          <span
            className="h-2 w-2 rounded-full shrink-0"
            style={{ background: STATUS_DOT[task.status] }}
          />
          <span className="flex-1 text-[14px] text-[var(--color-ink)] truncate">
            {task.title}
          </span>
          <span className="text-[11px] text-[var(--color-mute)] font-mono uppercase">
            {STATUS_LABEL[task.status]}
          </span>
          <button
            onClick={() => onToggleFocus(task.id, task.focused)}
            className={cn(
              "font-mono text-[10px] transition-colors",
              task.focused
                ? "text-[var(--color-accent-orange)]"
                : "text-[var(--color-mute)] hover:text-[var(--color-ink)]"
            )}
          >
            {task.focused ? "★" : "Focus"}
          </button>
        </div>
      ))}
    </div>
  );
}
