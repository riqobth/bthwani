import { useCallback, useEffect, useRef, useState } from 'react';
import { AppState } from 'react-native';
import { ServiceError } from '@bthwani/api-client';

/**
 * Shared foreground polling lifecycle for Customer parcel and ride workspaces.
 * Stops polling when backgrounded, busy, loading, restoring a checkpoint, or
 * when no active request exists; clears rows on 401/403 denial.
 */
export function useServiceRequestPolling<T>({
  enabled,
  fetchRows,
  onRows,
  onDenied,
  intervalMs = 12000,
}: {
  enabled: boolean;
  fetchRows: () => Promise<T[]>;
  onRows: (rows: T[]) => void;
  onDenied: () => void;
  intervalMs?: number;
}) {
  const [visible, setVisible] = useState(AppState.currentState === 'active');
  const [trackingStale, setTrackingStale] = useState(false);
  const readGeneration = useRef(0);

  useEffect(() => {
    const subscription = AppState.addEventListener('change', (state) => {
      if (state !== 'active') readGeneration.current++;
      setVisible(state === 'active');
    });
    return () => subscription.remove();
  }, []);

  useEffect(() => {
    if (!visible || !enabled) return;
    const generation = ++readGeneration.current;
    let timer: ReturnType<typeof setTimeout> | undefined;
    async function poll() {
      try {
        const next = await fetchRows();
        if (generation !== readGeneration.current) return;
        onRows(next);
        setTrackingStale(false);
      } catch (e) {
        if (generation !== readGeneration.current) return;
        setTrackingStale(true);
        if (e instanceof ServiceError && [401, 403].includes(e.status)) {
          setTrackingStale(false);
          onDenied();
          return;
        }
      }
      if (generation === readGeneration.current) {
        timer = setTimeout(() => void poll(), intervalMs);
      }
    }
    timer = setTimeout(() => void poll(), intervalMs);
    return () => {
      readGeneration.current++;
      clearTimeout(timer);
    };
  }, [enabled, fetchRows, intervalMs, onDenied, onRows, visible]);

  const reset = useCallback(() => {
    readGeneration.current++;
    setTrackingStale(false);
  }, []);

  return { trackingStale, reset };
}
