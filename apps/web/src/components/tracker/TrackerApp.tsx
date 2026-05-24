"use client";

import { Loader2 } from "lucide-react";
import { useApp } from "./AppProvider";
import { ConnectScreen } from "./ConnectScreen";
import { MainContent } from "./MainContent";
import { SettingsModal } from "./SettingsModal";
import { Sidebar } from "./Sidebar";
import { Topbar } from "./Topbar";

export function TrackerApp() {
  const { connected, loading } = useApp();

  if (loading) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-[var(--color-canvas)]">
        <Loader2 className="h-5 w-5 animate-spin text-[var(--color-mute)]" />
      </div>
    );
  }

  if (!connected) {
    return <ConnectScreen />;
  }

  return (
    <div className="flex h-screen min-h-0 bg-[var(--color-canvas)]">
      <Sidebar />
      <div className="flex flex-1 flex-col min-w-0 min-h-0">
        <Topbar />
        <main className="flex-1 overflow-auto p-8">
          <MainContent />
        </main>
      </div>
      <SettingsModal />
    </div>
  );
}
