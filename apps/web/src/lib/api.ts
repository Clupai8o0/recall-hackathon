const STORAGE_KEY = "recall.session.v1";

export type Session = { baseURL: string; token: string };

export function getSession(): Session | null {
  if (typeof window === "undefined") return null;
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    return raw ? JSON.parse(raw) : null;
  } catch {
    return null;
  }
}

export function setSession(session: Session) {
  localStorage.setItem(STORAGE_KEY, JSON.stringify(session));
}

export function clearSession() {
  localStorage.removeItem(STORAGE_KEY);
}

export async function api<T>(
  path: string,
  opts: {
    method?: string;
    body?: unknown;
    baseURL?: string;
    token?: string;
    signal?: AbortSignal;
  } = {}
): Promise<T> {
  const session = getSession();
  const base = opts.baseURL ?? session?.baseURL;
  const token = opts.token ?? session?.token;
  if (!base || !token) throw new Error("Not signed in");

  const res = await fetch(`${base}/v1${path}`, {
    method: opts.method ?? "GET",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${token}`,
    },
    body: opts.body == null ? undefined : JSON.stringify(opts.body),
    signal: opts.signal,
  });

  if (!res.ok) {
    let reason = res.statusText;
    try {
      const data = await res.json();
      if (data?.reason) reason = data.reason;
    } catch {
      /* ignore */
    }
    throw new Error(`${res.status} ${reason}`);
  }

  if (res.status === 204) return null as T;
  const text = await res.text();
  return text ? JSON.parse(text) : (null as T);
}

export const Projects = {
  list: () => api<Project[]>("/tracker/projects"),
  create: (body: Partial<Project>) =>
    api<Project>("/tracker/projects", { method: "POST", body }),
};

export const Tasks = {
  list: (params?: { projectID?: string; includeNonActive?: boolean }) => {
    const qs = new URLSearchParams();
    if (params?.projectID) qs.set("projectID", params.projectID);
    if (params?.includeNonActive) qs.set("includeNonActive", "1");
    const q = qs.toString();
    return api<Task[]>(`/tracker/tasks${q ? `?${q}` : ""}`);
  },
  create: (body: Partial<Task>) =>
    api<Task>("/tracker/tasks", { method: "POST", body }),
  update: (id: string, body: Partial<Task>) =>
    api<Task>(`/tracker/tasks/${id}`, { method: "PATCH", body }),
  approve: (id: string) =>
    api<Task>(`/tracker/tasks/${id}/approve`, { method: "POST" }),
  dismiss: (id: string) =>
    api<Task>(`/tracker/tasks/${id}/dismiss`, { method: "POST" }),
  setFocus: (id: string, focused: boolean) =>
    api<Task>(`/tracker/tasks/${id}/focus`, {
      method: "POST",
      body: { focused },
    }),
};

export const Labels = {
  list: () => api<Label[]>("/tracker/labels"),
};

export const Memory = {
  getProfile: () => api<{ markdown: string }>("/memory/profile"),
  getFacts: () => api<{ facts: MemoryFact[] }>("/memory/facts"),
  rebuild: () => api<void>("/memory/rebuild", { method: "POST" }),
};

export type Project = {
  id: string;
  name: string;
  summary?: string;
  colorHex: string;
  sortIndex: number;
  archivedAt?: string | null;
};

export type Task = {
  id: string;
  title: string;
  details?: string;
  status: string;
  priority: number;
  projectID?: string | null;
  reviewState: string;
  focused: boolean;
  labelIDs: string[];
  dueDate?: string | null;
  createdAt: string;
  updatedAt: string;
};

export type Label = {
  id: string;
  name: string;
  colorHex: string;
};

export type MemoryFact = {
  id: string;
  category: string;
  text: string;
};
