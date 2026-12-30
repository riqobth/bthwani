import type { components } from '../../generated/api.generated';
import type { ClientContext } from '../../client-context';
import type { Session } from '../identity/contracts';
import { ServiceError } from '../../service-error';
import { isNonNilUuid, isTimestamp, record, storeId, validCurrencyCode, validDraftText } from '../../validation/primitives';
import { validCoordPair } from '../geography/access-location-validation';

export type RideDestinationChange = components['schemas']['RideDestinationChange'];
export type RideDestinationCommand = components['schemas']['RideDestinationCommand'];
export type RideDestinationPoint = components['schemas']['RideDestinationPoint'];

function validPoint(v: unknown, requireCoordinates: boolean): boolean {
  if (!record(v) || Array.isArray(v) || !storeId(v.areaId) || typeof v.address !== 'string' ||
    !v.address || v.address !== v.address.trim() || Array.from(v.address).length > 240 || !validDraftText(v.address) ||
    (v.accessNote != null && (typeof v.accessNote !== 'string' || !v.accessNote || v.accessNote !== v.accessNote.trim() ||
      Array.from(v.accessNote).length > 160 || !validDraftText(v.accessNote)))) return false;
  if (v.latitude == null && v.longitude == null) return !requireCoordinates;
  return validCoordPair(v.latitude, v.longitude);
}

export function parseRideDestinationChange(v: unknown, rideId: number, id?: string): RideDestinationChange {
  const invalid = (): never => { throw new ServiceError(503); };
  if (!record(v) || Array.isArray(v) || !isNonNilUuid(v.id) || (id && v.id.toLowerCase() !== id.toLowerCase()) ||
    v.rideId !== rideId || !storeId(v.baseRevision) || !isTimestamp(v.expiresAt) ||
    !['requested','proposed','accepted','declined','support','expired'].includes(String(v.state)) ||
    !validPoint(v.original, false) || !validPoint(v.destination, true) || !record(v.original) ||
    !storeId(v.original.fareMinor) || !validCurrencyCode(v.original.currency) ||
    !storeId(v.ceilingMinor) || !record(v.basis) || v.basis.isEstimate !== true ||
    v.basis.currency !== v.original.currency || typeof v.basis.basisSummary !== 'string' ||
    !v.basis.basisSummary || !storeId(v.basis.minimumFareMinor) ||
    (v.basis.estimatedTotalMinor != null && !storeId(v.basis.estimatedTotalMinor)) ||
    (v.proposalMinor != null && (!storeId(v.proposalMinor) || v.proposalMinor > v.ceilingMinor)) ||
    (['proposed','accepted'].includes(String(v.state)) && !storeId(v.proposalMinor)) ||
    (v.state === 'accepted' ? !storeId(v.appliedRevision) : v.appliedRevision != null) ||
    (v.state === 'support' ? !storeId(v.supportCaseId) : v.supportCaseId != null)) return invalid();
  return v as RideDestinationChange;
}

export function rideDestinationOperations({ api, headers, writeHeaders, bounded }: ClientContext) {
  return {
    rideDestinationChange: (s: Session, rideId: number, id?: string) => bounded(async signal => {
      if (!storeId(rideId) || (id !== undefined && !isNonNilUuid(id))) throw new ServiceError(400);
      const r = id
        ? await api.GET('/mobility/ride-destinations/{id}/{changeId}', { signal, cache: 'no-store', headers: headers(s), params: { path: { id: rideId, changeId: id } } })
        : await api.GET('/mobility/ride-destinations/{id}', { signal, cache: 'no-store', headers: headers(s), params: { path: { id: rideId } } });
      if (r.response.status === 404) return null;
      if (!r.response.ok) throw new ServiceError(r.response.status);
      return parseRideDestinationChange(r.data, rideId, id);
    }),
    operatorRideDestinationChange: (s: Session, rideId: number) => bounded(async signal => {
      if (!storeId(rideId)) throw new ServiceError(400);
      const r = await api.GET('/operator/mobility/ride-destinations/{id}', { signal, cache: 'no-store', headers: headers(s), params: { path: { id: rideId } } });
      if (r.response.status === 404) return null;
      if (!r.response.ok) throw new ServiceError(r.response.status);
      return parseRideDestinationChange(r.data, rideId);
    }),
    changeRideDestination: (s: Session, rideId: number, command: RideDestinationCommand) => bounded(async signal => {
      if (!storeId(rideId) || !isNonNilUuid(command.id) || !storeId(command.revision) ||
        !['request','propose','accept','decline','support'].includes(command.action) ||
        (command.action === 'request' ? !validPoint(command.destination, true) : command.destination !== undefined) ||
        (command.action === 'propose' ? !storeId(command.amountMinor) : command.amountMinor !== undefined)) throw new ServiceError(400);
      const r = await api.POST('/mobility/ride-destinations/{id}', { signal, headers: writeHeaders(s), params: { path: { id: rideId } }, body: command });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      return parseRideDestinationChange(r.data, rideId, command.id);
    }),
  };
}
