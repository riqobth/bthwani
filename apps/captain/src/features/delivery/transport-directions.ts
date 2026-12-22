import type { CaptainParcel, CaptainRide } from '@bthwani/api-client';

export function rideDestination(ride: CaptainRide): string | undefined {
  if (!('pickupAddress' in ride) || !('dropoffAddress' in ride)) return undefined;
  if (ride.status === 'assigned' || ride.status === 'arrived') return ride.pickupAddress;
  if (ride.status === 'in_progress') return ride.dropoffAddress;
  return undefined;
}

export function parcelDestination(parcel: CaptainParcel): string | undefined {
  if (!('pickupAddress' in parcel) || !('dropoffAddress' in parcel)) return undefined;
  if (parcel.status === 'accepted') {
    if (parcel.pickupLatitude != null && parcel.pickupLongitude != null) {
      return `${parcel.pickupLatitude},${parcel.pickupLongitude}`;
    }
    return parcel.pickupAddress;
  }
  if (parcel.status === 'in_transit') {
    if (parcel.dropoffLatitude != null && parcel.dropoffLongitude != null) {
      return `${parcel.dropoffLatitude},${parcel.dropoffLongitude}`;
    }
    return parcel.dropoffAddress;
  }
  return undefined;
}
