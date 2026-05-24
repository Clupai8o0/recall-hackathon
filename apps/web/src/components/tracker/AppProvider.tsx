"use client";

import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useState,
  type ReactNode,
} from "react";
import {
  Projects,
  Tasks,
  Labels,
  clearSession,
  getSession,
  setSession,
  api,
  type Project,
  type Task,
  type Label,
} from "@/lib/api";
import type { MainView, Route } from "@/lib/tracker-constants";
import { MAX_FOCUS } from "@/lib/tracker-constants";

type AppContextValue = {
  connected: boolean;
  loading: boolean;
  baseURL: string;
  route: Route;
  mainView: MainView;
  tasks: Task[];
  projects: Project[];
  labels: Label[];
  setRoute: (route: Route) => void;
  setMainView: (view: MainView) => void;
  refresh: () => Promise<void>;
  connect: (token: string, baseURL: string) => Promise<void>;
  disconnect: () => void;
  inboxTasks: Task[];
  focusTasks: Task[];
  activeProjects: Project[];
  archivedProjects: Project[];
  showSettings: boolean;
  setShowSettings: (open: boolean) => void;
};

const AppContext = createContext<AppContextValue | null>(null);

export function useApp() {
  const ctx = useContext(AppContext);
  if (!ctx) throw new Error("useApp must be used within AppProvider");
  return ctx;
}

export function AppProvider({ children }: { children: ReactNode }) {
  const session = getSession();
  const [connected, setConnected] = useState(false);
  const [loading, setLoading] = useState(true);
  const [baseURL, setBaseURL] = useState(session?.baseURL ?? "http://127.0.0.1:7878");
  const [tasks, setTasks] = useState<Task[]>([]);
  const [projects, setProjects] = useState<Project[]>([]);
  const [labels, setLabels] = useState<Label[]>([]);
  const [route, setRouteState] = useState<Route>({ kind: "all-tasks" });
  const [mainView, setMainView] = useState<MainView>("board");
  const [showSettings, setShowSettings] = useState(false);

  const refresh = useCallback(async () => {
    const [t, p, l] = await Promise.all([
      Tasks.list({ includeNonActive: true }),
      Projects.list(),
      Labels.list(),
    ]);
    setTasks(t);
    setProjects(p.sort((a, b) => a.sortIndex - b.sortIndex));
    setLabels(l.sort((a, b) => a.name.localeCompare(b.name)));
  }, []);

  const connect = useCallback(
    async (token: string, url: string) => {
      await api("/health", { baseURL: url, token });
      setSession({ baseURL: url, token });
      setBaseURL(url);
      setConnected(true);
      await refresh();
      const first = (await Projects.list()).find((p) => !p.archivedAt);
      if (first) setRouteState({ kind: "project", id: first.id });
    },
    [refresh]
  );

  const disconnect = useCallback(() => {
    clearSession();
    setConnected(false);
    setTasks([]);
    setProjects([]);
    setLabels([]);
    setRouteState({ kind: "all-tasks" });
  }, []);

  const setRoute = useCallback((next: Route) => {
    setRouteState(next);
  }, []);

  useEffect(() => {
    const s = getSession();
    if (!s) {
      setLoading(false);
      return;
    }
    setBaseURL(s.baseURL);
    api("/health", { baseURL: s.baseURL, token: s.token })
      .then(() => refresh())
      .then(() => setConnected(true))
      .catch(() => clearSession())
      .finally(() => setLoading(false));
  }, [refresh]);

  useEffect(() => {
    if (!connected) return;
    const id = setInterval(() => {
      if (document.visibilityState === "visible") {
        Tasks.list({ includeNonActive: true })
          .then(setTasks)
          .catch(() => {});
      }
    }, 20_000);
    return () => clearInterval(id);
  }, [connected]);

  const inboxTasks = useMemo(
    () => tasks.filter((t) => t.reviewState === "proposed"),
    [tasks]
  );

  const focusTasks = useMemo(
    () =>
      tasks
        .filter((t) => t.focused && t.reviewState === "active")
        .slice(0, MAX_FOCUS),
    [tasks]
  );

  const activeProjects = useMemo(
    () => projects.filter((p) => !p.archivedAt),
    [projects]
  );

  const archivedProjects = useMemo(
    () => projects.filter((p) => p.archivedAt),
    [projects]
  );

  const value: AppContextValue = {
    connected,
    loading,
    baseURL,
    route,
    mainView,
    tasks,
    projects,
    labels,
    setRoute,
    setMainView,
    refresh,
    connect,
    disconnect,
    inboxTasks,
    focusTasks,
    activeProjects,
    archivedProjects,
    showSettings,
    setShowSettings,
  };

  return <AppContext.Provider value={value}>{children}</AppContext.Provider>;
}
