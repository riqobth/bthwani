import type { components } from '../../generated/api.generated';

export type ReservationOfferPackage = {
  id: number;
  title: string;
  timeWindow: string;
  durationLabel: string;
  priceMinor: number;
  originalPriceMinor: number | null;
  discountPercent: number | null;
  maxGuests: number | null;
  loyaltyPoints?: number | null;
};

export type ReservationOffer = components['schemas']['ReservationOfferCard'] & {
  coverImageUrl?: string | null;
  amenities?: string[];
  packageCount?: number;
  priceMinMinor?: number;
  priceMaxMinor?: number;
  hasDiscount?: boolean;
  maxDiscountPercent?: number | null;
};
export type ReservationOfferDetail = components['schemas']['ReservationOfferDetail'] & {
  coverImageUrl?: string | null;
  amenities?: string[];
  roomsSummary?: string;
  extraGuestFeeMinor?: number | null;
  lateCheckoutFeeMinor?: number | null;
  childrenPolicy?: string;
  locationLat?: number | null;
  locationLng?: number | null;
  bookingDepositMinor?: number | null;
  securityDepositMinor?: number | null;
  securityDepositNote?: string;
  weekendSurchargeMinor?: number | null;
  packageCount?: number;
  priceMinMinor?: number;
  priceMaxMinor?: number;
  hasDiscount?: boolean;
  maxDiscountPercent?: number | null;
  packages?: ReservationOfferPackage[];
};
export type ReservationAvailability = components['schemas']['ReservationAvailability'];
export type CustomerReservation = components['schemas']['CustomerReservation'];
export type CustomerReservationPage = components['schemas']['CustomerReservationPage'];
export type MerchantReservationOffer = components['schemas']['MerchantReservationOffer'];
export type MerchantReservation = components['schemas']['MerchantReservation'];
export type MerchantReservationWorkspace = components['schemas']['MerchantReservationsWorkspace'];
export type CreateReservationInput = components['schemas']['CreateReservationInput'];
export type CancelReservationInput = components['schemas']['CancelReservationInput'];
export type CreateReservationOfferInput = components['schemas']['CreateReservationOfferInput'] & {
  amenities?: string[];
  bookingDepositMinor?: number | null;
  securityDepositMinor?: number | null;
  securityDepositNote?: string;
  weekendSurchargeMinor?: number | null;
};
export type UpdateReservationOfferInput = components['schemas']['UpdateReservationOfferInput'];
export type CreateReservationBlockInput = components['schemas']['CreateReservationBlockInput'];
export type RemoveReservationBlockInput = components['schemas']['RemoveReservationBlockInput'];
export type ReservationTransitionInput = components['schemas']['ReservationTransitionInput'];
export type ReservationNotification = components['schemas']['ReservationNotification'];
export type ReservationNotificationPage = components['schemas']['ReservationNotificationPage'];
