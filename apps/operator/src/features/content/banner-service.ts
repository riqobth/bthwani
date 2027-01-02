import type { MerchandisingBanner } from '@bthwani/api-client';
import type { ServiceFilter } from '../../ui/service-filter';

// Placement and click destination are separate. A shared discovery banner can
// link to another service without changing where it appears.
export function bannerServices(banner: Pick<MerchandisingBanner, 'placement' | 'destination'>): ServiceFilter[] {
  const services: ServiceFilter[] = [];
  if (banner.placement === 'discovery_offers') services.push('shopping');
  if (banner.placement === 'reservations') services.push('reservations');
  switch (banner.destination.kind) {
    case 'browse':
    case 'store':
      services.push('shopping');
      break;
    case 'rides':
      services.push('rides');
      break;
    case 'market':
      services.push('classifieds');
      break;
    case 'reservations':
    case 'reservation_offer':
      services.push('reservations');
      break;
  }
  return [...new Set(services)];
}
