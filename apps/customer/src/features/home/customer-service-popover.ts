export function customerServicePopoverPosition(
  anchor: { x: number; y: number; width: number; height: number },
  viewportWidth: number,
  viewportHeight: number,
) {
  const width = Math.min(220, viewportWidth - 24);
  const left = Math.max(12, Math.min(anchor.x + anchor.width / 2 - width / 2, viewportWidth - width - 12));
  const below = anchor.y + anchor.height + 8;
  const top = below + 112 <= viewportHeight ? below : Math.max(12, anchor.y - 120);
  return { left, top };
}
