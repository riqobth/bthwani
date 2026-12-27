import { useCallback, useState } from 'react';
import type { ActiveServiceArea, CustomerAddress } from '@bthwani/api-client';
import { savedAddressPin } from '../addresses/saved-address-pin';

type Stop = 'pickup' | 'dropoff';
type Location = {
  areaId: number | undefined;
  address: string;
  accessNote: string;
  latitude: string;
  longitude: string;
};
type Locations = Record<Stop, Location>;

function emptyLocation(areaId?: number): Location {
  return { areaId, address: '', accessNote: '', latitude: '', longitude: '' };
}

export function useTransportLocations() {
  const [locations, setLocations] = useState<Locations>(() => ({
    pickup: emptyLocation(),
    dropoff: emptyLocation(),
  }));

  const update = useCallback((stop: Stop, change: (location: Location) => Location) => {
    setLocations(current => ({ ...current, [stop]: change(current[stop]) }));
  }, []);

  const changeLocation = useCallback((stop: Stop, areaId: number | undefined, address: string) => {
    update(stop, current => current.areaId === areaId && current.address === address
      ? current
      : { ...emptyLocation(areaId), address });
  }, [update]);

  const setAccessNote = useCallback((stop: Stop, accessNote: string) => {
    update(stop, current => ({ ...current, accessNote }));
  }, [update]);

  const setPin = useCallback((stop: Stop, latitude: string, longitude: string) => {
    update(stop, current => ({ ...current, latitude, longitude }));
  }, [update]);

  const selectAddress = useCallback((stop: Stop, saved: CustomerAddress) => {
    const [latitude, longitude] = savedAddressPin(saved);
    update(stop, current => {
      const sameLocation = current.areaId === saved.serviceAreaId &&
        current.address === saved.address && current.latitude === latitude && current.longitude === longitude;
      return {
        areaId: saved.serviceAreaId,
        address: saved.address,
        latitude,
        longitude,
        accessNote: sameLocation ? current.accessNote : '',
      };
    });
  }, [update]);

  const reconcileAreas = useCallback((areas: ActiveServiceArea[], initialize: boolean) => {
    const reconcile = (current: Location): Location => {
      if (current.areaId === undefined) {
        return initialize ? { ...current, areaId: areas[0]?.serviceAreaId } : current;
      }
      return areas.some(area => area.serviceAreaId === current.areaId) ? current : emptyLocation();
    };
    setLocations(current => ({ pickup: reconcile(current.pickup), dropoff: reconcile(current.dropoff) }));
  }, []);

  const clearAreas = useCallback(() => {
    setLocations(current => ({
      pickup: { ...current.pickup, areaId: undefined },
      dropoff: { ...current.dropoff, areaId: undefined },
    }));
  }, []);

  const resetDetails = useCallback(() => {
    setLocations(current => ({
      pickup: emptyLocation(current.pickup.areaId),
      dropoff: emptyLocation(current.dropoff.areaId),
    }));
  }, []);

  const swap = useCallback(() => {
    setLocations(current => ({ pickup: current.dropoff, dropoff: current.pickup }));
  }, []);

  return { ...locations, changeLocation, setAccessNote, setPin, selectAddress, reconcileAreas, clearAreas, resetDetails, swap };
}
