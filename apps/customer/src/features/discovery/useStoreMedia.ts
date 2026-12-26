import { useEffect, useState } from "react";
import { AppState, Platform } from "react-native";
import type { productClient, PublicStoreMedia } from "@bthwani/api-client";

export function useStoreMedia(
  api: ReturnType<typeof productClient>,
  ids: number[],
  refreshKey = false,
) {
  const key = ids.join(",");
  const [attempt, setAttempt] = useState(0);
  const [read, setRead] = useState<{
    api: typeof api;
    key: string;
    rows: PublicStoreMedia[];
    failed: boolean;
  }>();
  useEffect(() => {
    const refresh = () => setAttempt((n) => n + 1);
    const subscription = AppState.addEventListener("change", (state) => {
      if (state === "active") refresh();
    });
    if (Platform.OS === "web") window.addEventListener("focus", refresh);
    const timer = setInterval(() => {
      if (Platform.OS !== "web" || document.visibilityState === "visible")
        refresh();
    }, 60000);
    return () => {
      subscription.remove();
      clearInterval(timer);
      if (Platform.OS === "web") window.removeEventListener("focus", refresh);
    };
  }, []);
  // biome-ignore lint/correctness/useExhaustiveDependencies: attempt and refreshKey request a fresh read.
  useEffect(() => {
    if (!key) return;
    let live = true;
    void api.publicStoreMedia(key.split(",").map(Number)).then(
      (rows) => {
        if (live)
          setRead({ api, key, rows, failed: false });
      },
      () => {
        if (live)
          setRead({ api, key, rows: [], failed: true });
      },
    );
    return () => {
      live = false;
    };
  }, [api, key, attempt, refreshKey]);
  // Keep the current public images visible while refreshing the same Stores.
  const current = read?.api === api && read.key === key ? read : undefined;
  return {
    rows: current?.rows ?? [],
    failed: current?.failed ?? false,
    retry: () => setAttempt((n) => n + 1),
  };
}
