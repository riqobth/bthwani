import { useCallback, useRef, useState } from "react";
import type { ActiveServiceArea, CustomerAddress } from "@bthwani/api-client";
import { savedAddressPin } from "../addresses/saved-address-pin";
import {
  changeTransportLocation,
  changeTransportArea,
  emptyTransportLocation,
  reconcileTransportLocations,
  type TransportLocation,
  type TransportLocations,
  type TransportStop,
} from "./transport-locations";

export function useTransportLocations() {
  const areasInitialized = useRef(false);
  const [locations, setLocations] = useState<TransportLocations>(() => ({
    pickup: emptyTransportLocation(),
    dropoff: emptyTransportLocation(),
  }));

  const update = useCallback((stop: TransportStop, change: (location: TransportLocation) => TransportLocation) => {
    setLocations(current => ({ ...current, [stop]: change(current[stop]) }));
  }, []);

  const changeLocation = useCallback((stop: TransportStop, areaId: number | undefined, address: string) => {
    update(stop, current => changeTransportLocation(current, areaId, address));
  }, [update]);

  // Address text describes the independently selected pin.
  const changeAddressText = useCallback((stop: TransportStop, address: string) => {
    update(stop, current => ({ ...current, address }));
  }, [update]);

  const changeArea = useCallback((stop: TransportStop, areaId: number) => {
    update(stop, current => changeTransportArea(current, areaId));
  }, [update]);

  const setAccessNote = useCallback((stop: TransportStop, accessNote: string) => {
    update(stop, current => ({ ...current, accessNote }));
  }, [update]);

  const setPin = useCallback((stop: TransportStop, latitude: string, longitude: string) => {
    update(stop, current => ({ ...current, latitude, longitude }));
  }, [update]);

  const selectAddress = useCallback((stop: TransportStop, saved: CustomerAddress) => {
    const [latitude, longitude] = savedAddressPin(saved);
    update(stop, current => {
      const sameLocation = current.areaId === saved.serviceAreaId &&
        current.address === saved.address && current.latitude === latitude && current.longitude === longitude;
      return {
        areaId: saved.serviceAreaId,
        address: saved.address,
        latitude,
        longitude,
        accessNote: sameLocation ? current.accessNote : "",
      };
    });
  }, [update]);

  const reconcileAreas = useCallback((areas: ActiveServiceArea[]) => {
    const initialize = !areasInitialized.current;
    if (areas.length) areasInitialized.current = true;
    setLocations(current => reconcileTransportLocations(current, areas, initialize));
  }, []);

  const resetDetails = useCallback(() => {
    setLocations(current => ({
      pickup: emptyTransportLocation(current.pickup.areaId),
      dropoff: emptyTransportLocation(current.dropoff.areaId),
    }));
  }, []);

  const swap = useCallback(() => {
    setLocations(current => ({ pickup: current.dropoff, dropoff: current.pickup }));
  }, []);

  return { ...locations, changeLocation, changeAddressText, changeArea, setAccessNote, setPin, selectAddress, reconcileAreas, resetDetails, swap };
}
