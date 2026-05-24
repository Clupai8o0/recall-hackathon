"use client";

import { AppProvider } from "@/components/tracker/AppProvider";
import { TrackerApp } from "@/components/tracker/TrackerApp";

export default function AppPage() {
  return (
    <AppProvider>
      <TrackerApp />
    </AppProvider>
  );
}
