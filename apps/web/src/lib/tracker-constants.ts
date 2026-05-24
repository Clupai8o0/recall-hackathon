export const STATUS_ORDER = [
  "backlog",
  "todo",
  "inProgress",
  "done",
  "canceled",
] as const;

export const MAX_FOCUS = 3;

export const STATUS_LABEL: Record<string, string> = {
  backlog: "Backlog",
  todo: "Todo",
  inProgress: "In progress",
  done: "Done",
  canceled: "Canceled",
};

export const STATUS_DOT: Record<string, string> = {
  backlog: "var(--color-stone)",
  todo: "var(--color-mute)",
  inProgress: "var(--color-accent-blue)",
  done: "var(--color-accent-green)",
  canceled: "var(--color-stone)",
};

export const PRIORITY = [
  { value: 0, label: "No priority", color: "#62666d" },
  { value: 1, label: "Low", color: "#8a8f98" },
  { value: 2, label: "Medium", color: "#d0d6e0" },
  { value: 3, label: "High", color: "#828fff" },
  { value: 4, label: "Urgent", color: "#e5484d" },
];

export const PROJECT_COLORS = [
  "#5e6ad2",
  "#27a644",
  "#e5484d",
  "#f7c948",
  "#3d8bff",
  "#a16bff",
  "#ec4899",
  "#0ea5e9",
];

export const GEMINI_MODEL_PRESETS = [
  "gemini-2.5-flash-lite",
  "gemini-2.5-flash",
  "gemini-2.5-pro",
];

export type Route =
  | { kind: "all-tasks" }
  | { kind: "focus" }
  | { kind: "assistant" }
  | { kind: "memory" }
  | { kind: "inbox" }
  | { kind: "stats" }
  | { kind: "archive" }
  | { kind: "project"; id: string };

export type MainView = "board" | "list" | "notes";
