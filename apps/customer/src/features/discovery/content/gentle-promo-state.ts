export const GENTLE_PROMO_COOLDOWN_MS = 24 * 60 * 60 * 1000;
const STORAGE_PREFIX = "bthwani.gentle_promo.dismissed.";
const memoryDismissed = new Map<number, number>();

function readDismissedAt(campaignId: number): number | null {
  try {
    if (typeof globalThis.localStorage !== "undefined") {
      const raw = globalThis.localStorage.getItem(`${STORAGE_PREFIX}${campaignId}`);
      if (raw) {
        const parsed = Number(raw);
        if (Number.isFinite(parsed) && parsed > 0) return parsed;
      }
    }
  } catch {
    // Fallback to in-memory map when storage is unavailable.
  }
  return memoryDismissed.get(campaignId) ?? null;
}

export function dismissGentlePromo(campaignId: number, nowMs = Date.now()): void {
  memoryDismissed.set(campaignId, nowMs);
  try {
    if (typeof globalThis.localStorage !== "undefined") {
      globalThis.localStorage.setItem(`${STORAGE_PREFIX}${campaignId}`, String(nowMs));
    }
  } catch {
    // Safe no-op when storage is blocked or full.
  }
}

export function shouldShowGentlePromo(
  campaign: { id: number; endsAt: string },
  nowMs = Date.now(),
  cooldownMs = GENTLE_PROMO_COOLDOWN_MS,
): boolean {
  const endsAtMs = Date.parse(campaign.endsAt);
  if (!Number.isFinite(endsAtMs) || endsAtMs <= nowMs) return false;
  const dismissedAt = readDismissedAt(campaign.id);
  if (dismissedAt !== null && nowMs - dismissedAt < cooldownMs) return false;
  return true;
}

export function pickGentlePromo<T extends { id: number; endsAt: string }>(
  campaigns: readonly T[],
  nowMs = Date.now(),
  cooldownMs = GENTLE_PROMO_COOLDOWN_MS,
): T | null {
  for (const campaign of campaigns) {
    if (shouldShowGentlePromo(campaign, nowMs, cooldownMs)) {
      return campaign;
    }
  }
  return null;
}

export function resetGentlePromoMemory(): void {
  memoryDismissed.clear();
}
