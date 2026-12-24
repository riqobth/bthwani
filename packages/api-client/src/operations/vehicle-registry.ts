import type { ClientContext } from '../client-context';
import type { Session } from '../contracts';
import type { components } from '../generated/api.generated';
import { ServiceError } from '../service-error';
import {
  isNonNilUuid, isTimestamp, nonnegativeMinor, optionalTrimmedText, record, storeId, trimmedText,
} from '../validation/primitives';

type Schemas = components['schemas'];
export type RegisteredVehicle = Schemas['RegisteredVehicle'];
export type VehicleRegistrySelection = Schemas['VehicleRegistrySelection'];
export type CaptainVehicleRegistryPage = Schemas['CaptainVehicleRegistryPage'];
export type OperatorVehicleRegistryPage = Schemas['OperatorVehicleRegistryPage'];
export type VehicleIdentityAuthority = Schemas['VehicleIdentityAuthority'];
export type RegisterVehicleInput = Schemas['RegisterVehicleInput'];
export type UpdateRegisteredVehicleInput = Schemas['UpdateRegisteredVehicleInput'];
export type SelectRegisteredVehicleInput = Schemas['SelectRegisteredVehicleInput'];
export type ReviewRegisteredVehicleInput = Schemas['ReviewRegisteredVehicleInput'];

const invalid = (): never => { throw new ServiceError(503); };
const bad = (): never => { throw new ServiceError(400); };
const vehicleTypes = new Set(['bicycle', 'motorcycle', 'car', 'van']);
const states = new Set(['pending', 'verified', 'rejected', 'duplicate']);
const exact = (v: unknown, keys: string[]): v is Record<string, unknown> =>
  record(v) && !Array.isArray(v) && Object.keys(v).length === keys.length &&
  keys.every(key => Object.prototype.hasOwnProperty.call(v, key));
const detailKeys = ['requestId', 'vehicleType', 'plateNumber', 'makeModel', 'color'];
const vehicleKeys = [
  'id', 'captainPersonId', 'revision', 'identityRevision', 'vehicleType', 'plateNumber',
  'makeModel', 'color', 'verificationState', 'reviewNote', 'canonicalVehicleId', 'createdAt', 'updatedAt',
];

function vehicle(value: unknown, operator: boolean): RegisteredVehicle {
  if (!exact(value, vehicleKeys) || !storeId(value.id) || !storeId(value.captainPersonId) ||
    !storeId(value.revision) || !storeId(value.identityRevision) || value.identityRevision > value.revision ||
    typeof value.vehicleType !== 'string' || !vehicleTypes.has(value.vehicleType) ||
    typeof value.verificationState !== 'string' || !states.has(value.verificationState) ||
    !isTimestamp(value.createdAt) || !isTimestamp(value.updatedAt) ||
    (operator && value.verificationState === 'duplicate' && value.canonicalVehicleId === null) ||
    (value.verificationState === 'pending' && value.reviewNote !== null) ||
    ((value.verificationState === 'rejected' || value.verificationState === 'duplicate') && !value.reviewNote) ||
    (value.canonicalVehicleId !== null && (!operator || !storeId(value.canonicalVehicleId) ||
      value.canonicalVehicleId === value.id || value.verificationState !== 'duplicate'))) return invalid();
  try {
    trimmedText(value.plateNumber, 32, 503);
    trimmedText(value.makeModel, 80, 503);
    trimmedText(value.color, 40, 503);
    if (value.reviewNote !== null) optionalTrimmedText(value.reviewNote, 240, true, 503);
  } catch { return invalid(); }
  return value as RegisteredVehicle;
}

function selection(value: unknown): VehicleRegistrySelection {
  if (!exact(value, ['vehicleId', 'revision']) || !nonnegativeMinor(value.revision) ||
    (value.vehicleId !== null && (!storeId(value.vehicleId) || value.revision < 1))) return invalid();
  return value as VehicleRegistrySelection;
}

function page(value: unknown, operator: boolean, before?: number):
  CaptainVehicleRegistryPage | OperatorVehicleRegistryPage {
  if (!exact(value, operator ? ['items', 'more'] : ['items', 'more', 'selection']) ||
    !Array.isArray(value.items) || value.items.length > 50 || typeof value.more !== 'boolean' ||
    (value.more && value.items.length !== 50)) return invalid();
  const items = value.items.map(item => vehicle(item, operator));
  if (items.some((item, i) => (before !== undefined && item.id >= before) ||
    (i > 0 && (items[i - 1]?.id ?? 0) <= item.id) ||
    (!operator && i > 0 && items[0]?.captainPersonId !== item.captainPersonId))) return invalid();
  if (operator) return { items, more: value.more };
  return { items, more: value.more, selection: selection(value.selection) };
}

function command(id: unknown) {
  if (!isNonNilUuid(id) || id !== id.toLowerCase()) bad();
}
function fields(input: RegisterVehicleInput | UpdateRegisteredVehicleInput, update: boolean) {
  if (!exact(input, update ? [...detailKeys, 'revision'] : detailKeys)) bad();
  command(input.requestId);
  if (!vehicleTypes.has(input.vehicleType)) bad();
  trimmedText(input.plateNumber, 32, 400);
  trimmedText(input.makeModel, 80, 400);
  trimmedText(input.color, 40, 400);
}
function id(value: unknown) { if (!storeId(value)) bad(); }
function rev(value: unknown) { if (!nonnegativeMinor(value) || value >= Number.MAX_SAFE_INTEGER) bad(); }
function matchesFields(v: RegisteredVehicle, b: RegisterVehicleInput | UpdateRegisteredVehicleInput) {
  return v.vehicleType === b.vehicleType && v.plateNumber === b.plateNumber &&
    v.makeModel === b.makeModel && v.color === b.color;
}
function result(response: Response, data: unknown): unknown {
  if (!response.ok) throw new ServiceError(response.status);
  return data;
}

export function vehicleRegistryOperations({ api, headers, writeHeaders, bounded }: ClientContext) {
  return {
    captainVehicleRegistry: (s: Session, before?: number) => bounded(async signal => {
      if (before !== undefined) id(before);
      const r = await api.GET('/captain/vehicle-registry', {
        signal, headers: headers(s), params: { query: before === undefined ? {} : { before } },
      });
      return page(result(r.response, r.data), false, before) as CaptainVehicleRegistryPage;
    }),
    registerCaptainVehicle: (s: Session, body: RegisterVehicleInput) => bounded(async signal => {
      fields(body, false);
      const r = await api.POST('/captain/vehicle-registry', { signal, headers: writeHeaders(s), body });
      const v = vehicle(result(r.response, r.data), false);
      if (v.revision !== 1 || v.identityRevision !== 1 || v.verificationState !== 'pending' || !matchesFields(v, body)) return invalid();
      return v;
    }),
    updateCaptainRegisteredVehicle: (s: Session, vehicleId: number, body: UpdateRegisteredVehicleInput) =>
      bounded(async signal => {
        id(vehicleId); fields(body, true); id(body.revision); rev(body.revision);
        const r = await api.PUT('/captain/vehicle-registry/{vehicleId}', {
          signal, headers: writeHeaders(s), params: { path: { vehicleId } }, body,
        });
        const v = vehicle(result(r.response, r.data), false);
        if (v.id !== vehicleId || !matchesFields(v, body) || v.revision !== body.revision + 1) return invalid();
        return v;
      }),
    selectCaptainRegisteredVehicle: (s: Session, body: SelectRegisteredVehicleInput) =>
      bounded(async signal => {
        if (!exact(body, ['requestId', 'vehicleId', 'selectionRevision'])) bad();
        command(body.requestId); id(body.vehicleId); rev(body.selectionRevision);
        const r = await api.PUT('/captain/vehicle-registry/selection', {
          signal, headers: writeHeaders(s), body,
        });
        const v = selection(result(r.response, r.data));
        if (v.vehicleId !== body.vehicleId || v.revision !== body.selectionRevision + 1) return invalid();
        return v;
      }),
    operatorVehicleRegistry: (s: Session, before?: number) => bounded(async signal => {
      if (before !== undefined) id(before);
      const r = await api.GET('/operator/fleet/vehicle-registry', {
        signal, headers: writeHeaders(s), params: { query: before === undefined ? {} : { before } },
      });
      return page(result(r.response, r.data), true, before) as OperatorVehicleRegistryPage;
    }),
    vehicleIdentityAuthorities: (s: Session) => bounded(async signal => {
      const r = await api.GET('/operator/fleet/vehicle-identity-authorities', { signal, headers: writeHeaders(s) });
      const data = result(r.response, r.data);
      if (!Array.isArray(data)) return invalid();
      const seen = new Set<string>();
      for (const item of data) {
        if (!exact(item, ['namespace', 'label'])) return invalid();
        try {
          const name = trimmedText(item.namespace, 80, 503);
          trimmedText(item.label, 120, 503);
        if (!/^[a-z][a-z0-9_]{0,79}$/.test(name) || seen.has(name)) return invalid();
          seen.add(name);
        } catch { return invalid(); }
      }
      return data as VehicleIdentityAuthority[];
    }),
    reviewRegisteredVehicle: (s: Session, vehicleId: number, body: ReviewRegisteredVehicleInput) =>
      bounded(async signal => {
        if (!record(body)) bad();
        const keys = ['requestId', 'revision', 'decision', 'note'];
        if (body.decision === 'verified' || body.decision === 'duplicate') keys.push('identityNamespace', 'identityReference');
        if (body.decision === 'duplicate') keys.push('canonicalVehicleId');
        if (!exact(body, keys)) bad();
        id(vehicleId); command(body.requestId); id(body.revision); rev(body.revision);
        optionalTrimmedText(body.note, 240, body.decision === 'rejected', 400);
        if (!['verified', 'rejected', 'duplicate'].includes(body.decision)) bad();
        if (body.decision === 'verified' || body.decision === 'duplicate') {
          const namespace = trimmedText(body.identityNamespace, 80, 400);
          const reference = trimmedText(body.identityReference, 160, 400);
          if (!/^[a-z][a-z0-9_]{0,79}$/.test(namespace) || !/^[A-Z0-9]{1,160}$/.test(reference)) bad();
        } else if (body.identityNamespace !== undefined || body.identityReference !== undefined) bad();
        if (body.decision === 'duplicate') {
          if (!body.note) bad();
          id(body.canonicalVehicleId);
          if (body.canonicalVehicleId === vehicleId) bad();
        } else if (body.canonicalVehicleId !== undefined) bad();
        const r = await api.POST('/operator/fleet/vehicle-registry/{vehicleId}/review', {
          signal, headers: writeHeaders(s), params: { path: { vehicleId } }, body,
        });
        const v = vehicle(result(r.response, r.data), true);
        if (v.id !== vehicleId || v.revision !== body.revision + 1 ||
          v.verificationState !== body.decision || (v.reviewNote ?? '') !== body.note ||
          v.canonicalVehicleId !== (body.canonicalVehicleId ?? null)) return invalid();
        return v;
      }),
  };
}
