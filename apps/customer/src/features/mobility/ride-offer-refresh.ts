// Keep one read in flight and refresh immediately after returning to the app.
export function startRideOfferRefresh<T>(
  read: () => Promise<T>,
  receive: (value: T) => void,
  failed: () => void,
  initiallyActive: boolean,
) {
  let active = initiallyActive;
  let stopped = false;
  let reading = false;
  let generation = 0;
  let timer: ReturnType<typeof setTimeout> | undefined;

  function clear() {
    if (timer !== undefined) clearTimeout(timer);
    timer = undefined;
  }

  async function poll() {
    if (stopped || !active || reading) return;
    clear();
    reading = true;
    const current = generation;
    try {
      const value = await read();
      if (!stopped && active && current === generation) receive(value);
    } catch {
      if (!stopped && active && current === generation) failed();
    } finally {
      reading = false;
      if (!stopped && active) timer = setTimeout(() => void poll(), current === generation ? 10000 : 0);
    }
  }

  if (active) void poll();
  return {
    setActive(next: boolean) {
      if (stopped || active === next) return;
      active = next;
      generation++;
      clear();
      if (active) void poll();
    },
    stop() {
      stopped = true;
      generation++;
      clear();
    },
  };
}
