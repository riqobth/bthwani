export function customerServicePopoverPosition(
  anchor: { x: number; y: number; width: number; height: number },
  viewportWidth: number,
  viewportHeight: number,
  preferredWidth = 264,
  preferredHeight = 180,
) {
  const width = Math.max(0, Math.min(preferredWidth, viewportWidth - 24));
  const height = Math.max(0, Math.min(preferredHeight, viewportHeight - 24));
  const left = Math.max(12, Math.min(anchor.x + anchor.width / 2 - width / 2, viewportWidth - width - 12));
  const below = anchor.y + anchor.height + 8;
  const top = below + height <= viewportHeight - 12 ? below : Math.max(12, anchor.y - height - 8);
  return { left, top, width, height };
}
