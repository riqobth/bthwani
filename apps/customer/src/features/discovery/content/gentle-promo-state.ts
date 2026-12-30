export const GENTLE_PROMO_COOLDOWN_MS = 24 * 60 * 60 * 1000;
const STORAGE_PREFIX = "bthwani.gentle_promo.dismissed.";
const LAST_SHOWN_KEY = "bthwani.gentle_promo.last_shown";
const memoryDismissed = new Map<number, number>();
let memoryLastShown: number | null = null;
let nativeStorage: { read: (key: string) => string | null; write: (key: string, value: string) => void } | null = null;

export function configureGentlePromoStorage(storage: NonNullable<typeof nativeStorage>): void {
  nativeStorage = storage;
}

function readPromoValue(key: string): string | null {
  return nativeStorage ? nativeStorage.read(key) : globalThis.localStorage?.getItem(key) ?? null;
}

function writePromoValue(key: string, value: string): void {
  if (nativeStorage) nativeStorage.write(key, value);
  else globalThis.localStorage?.setItem(key, value);
}

function lastShownAt(): number | null {
  try {
    const raw = readPromoValue(LAST_SHOWN_KEY);
    const parsed = raw === null ? NaN : Number(raw);
    if (Number.isFinite(parsed) && parsed > 0) return Math.max(parsed, memoryLastShown ?? 0);
  } catch {
    // The in-memory value covers unavailable storage.
  }
  return memoryLastShown;
}

export function markGentlePromoShown(nowMs: number = Date.now()): void {
  memoryLastShown = nowMs;
  try {
    writePromoValue(LAST_SHOWN_KEY, String(nowMs));
  } catch {
    // Keep the session cooldown when storage is unavailable.
  }
}

function readDismissedAt(campaignId: number): number | null {
  try {
    const raw = readPromoValue(`${STORAGE_PREFIX}${campaignId}`);
    if (raw) {
      const parsed = Number(raw);
      if (Number.isFinite(parsed) && parsed > 0) return Math.max(parsed, memoryDismissed.get(campaignId) ?? 0);
    }
  } catch {
    // Fallback to in-memory map when storage is unavailable.
  }
  return memoryDismissed.get(campaignId) ?? null;
}

export function dismissGentlePromo(campaignId: number, nowMs = Date.now()): void {
  memoryDismissed.set(campaignId, nowMs);
  try {
    writePromoValue(`${STORAGE_PREFIX}${campaignId}`, String(nowMs));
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
  const shownAt = lastShownAt();
  if (shownAt !== null && nowMs >= shownAt && nowMs - shownAt < cooldownMs) return false;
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
  memoryLastShown = null;
}
