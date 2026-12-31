import type { MerchandisingBanner } from '@bthwani/api-client';

export function sortBanners(items: MerchandisingBanner[]): MerchandisingBanner[] {
  return [...items].sort((a, b) => a.sortOrder - b.sortOrder || b.id - a.id);
}
