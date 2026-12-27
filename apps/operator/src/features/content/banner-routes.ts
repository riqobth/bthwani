import type { MerchandisingBanner } from '@bthwani/api-client';
import { bannerRouteOptions as routeOptions } from './BannerFormFields';

export function parseRoute(targetRoute: string): { routeKind: string; storeId?: number } {
  if (targetRoute.startsWith('store:')) {
    const id = Number(targetRoute.slice(6));
    if (Number.isSafeInteger(id) && id > 0) {
      return { routeKind: 'store', storeId: id };
    }
  }
  return { routeKind: routeOptions.some(o => o.value === targetRoute) ? targetRoute : 'none' };
}

export function buildRoute(routeKind: string, storeId?: number): string {
  if (routeKind === 'store' && storeId && Number.isSafeInteger(storeId) && storeId > 0) {
    return `store:${storeId}`;
  }
  return routeKind;
}

export function formatRouteLabel(route: string): string {
  if (route.startsWith('store:')) {
    return `متجر #${route.slice(6)}`;
  }
  return routeOptions.find(o => o.value === route)?.label ?? route;
}

export function sortBanners(items: MerchandisingBanner[]): MerchandisingBanner[] {
  return [...items].sort((a, b) => a.sortOrder - b.sortOrder || b.id - a.id);
}
