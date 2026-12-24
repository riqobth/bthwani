// Async responses may update the workspace only while the initiating view is current.
export function createServiceRequestNavigation() {
  let revision = 0;
  const isCurrent = (captured: number) => captured === revision;
  return {
    capture: () => revision,
    advance: () => ++revision,
    isCurrent,
    applyIfCurrent: (captured: number, apply: () => void) => {
      if (!isCurrent(captured)) return false;
      apply();
      return true;
    },
  };
}
