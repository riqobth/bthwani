import type { ClientContext } from '../../client-context';
import type {Session} from '../identity/contracts';
import type { components } from '../../generated/api.generated.ts';
import { ServiceError } from '../../service-error';
import {
  isNonNilUuid, isTimestamp, nonnegativeMinor, record, storeId, trimmedText,
} from '../../validation/primitives';

type Schemas = components['schemas'];
export type VehicleAssignmentContext = Schemas['VehicleAssignmentContext'];
export type VehicleAssignmentActivation = Schemas['VehicleAssignmentActivation'];
export type ActivateVehicleAssignmentInput = Schemas['ActivateVehicleAssignmentInput'];
export type AssignmentDocumentType = Schemas['AssignmentDocumentType'];
export type AssignmentDocument = Schemas['AssignmentDocument'];
export type AssignmentDocumentPage = Schemas['AssignmentDocumentPage'];
export type SubmitAssignmentDocumentInput = Schemas['SubmitAssignmentDocumentInput'];
export type ReviewAssignmentDocumentInput = Schemas['ReviewAssignmentDocumentInput'];
export type RegisteredVehicleHold = Schemas['RegisteredVehicleHold'];
export type RegisteredVehicleHoldPage = Schemas['RegisteredVehicleHoldPage'];
export type PlaceRegisteredVehicleHoldInput = Schemas['PlaceRegisteredVehicleHoldInput'];
export type ReleaseRegisteredVehicleHoldInput = Schemas['ReleaseRegisteredVehicleHoldInput'];
export type ReconcileLegacyVehicleHoldInput = Schemas['ReconcileLegacyVehicleHoldInput'];
export type LegacyVehicleHoldBinding = Schemas['LegacyVehicleHoldBinding'];
export type VehicleServicePolicyService = Schemas['VehicleServicePolicyService'];
export type VehicleAssignmentDocumentRule = Schemas['VehicleAssignmentDocumentRule'];
export type VehicleServicePolicyRules = Schemas['VehicleServicePolicyRules'];
export type VehicleServicePolicy = Schemas['VehicleServicePolicy'];
export type PublishVehicleServicePolicyInput = Schemas['PublishVehicleServicePolicyInput'];

const invalid = (): never => { throw new ServiceError(503); };
const bad = (): never => { throw new ServiceError(400); };
const services = new Set<VehicleServicePolicyService>(['store', 'ride', 'parcel', 'shopping']);
const docTypes = new Set<AssignmentDocumentType>(['driver_license', 'vehicle_registration', 'insurance']);
const vehicleTypes = new Set(['bicycle', 'motorcycle', 'car', 'van']);
const expiryRules = new Set(['ignore', 'inclusive', 'exclusive']);
const rideClasses = new Set(['economy', 'comfort', 'motorcycle']);
const decisions = new Set(['verified', 'rejected']);
const dateRe = /^[0-9]{4}-[0-9]{2}-[0-9]{2}$/;

function assertUuid(id: unknown) {
  if (!isNonNilUuid(id) || id !== id.toLowerCase()) bad();
}
function assertId(value: unknown) {
  if (!storeId(value)) bad();
}
function assertRev(value: unknown, allowZero = false) {
  if (!nonnegativeMinor(value) || value >= Number.MAX_SAFE_INTEGER || (!allowZero && value < 1)) bad();
}
function assertService(value: unknown): asserts value is VehicleServicePolicyService {
  if (typeof value !== 'string' || !services.has(value as VehicleServicePolicyService)) bad();
}
function result(response: Response, data: unknown): unknown {
  if (!response.ok) throw new ServiceError(response.status);
  return data;
}
function parseContext(value: unknown): VehicleAssignmentContext {
  if (!record(value) || typeof value.active !== 'boolean' || !storeId(value.revision) ||
    !record(value.selection) || !nonnegativeMinor(value.selection.revision) ||
    (value.selection.vehicleId !== null && (!storeId(value.selection.vehicleId) || value.selection.revision < 1)) ||
    (value.identityRevision !== null && !storeId(value.identityRevision))) return invalid();
  return value as VehicleAssignmentContext;
}
function parseActivation(value: unknown): VehicleAssignmentActivation {
  if (!record(value) || typeof value.active !== 'boolean' || !storeId(value.revision)) return invalid();
  return value as VehicleAssignmentActivation;
}
function parseDoc(value: unknown): AssignmentDocument {
  if (!record(value) || !storeId(value.id) || !storeId(value.captainPersonId) ||
    (value.vehicleId !== null && !storeId(value.vehicleId)) ||
    (value.identityRevision !== null && !storeId(value.identityRevision)) ||
    typeof value.type !== 'string' || !docTypes.has(value.type as AssignmentDocumentType) ||
    typeof value.number !== 'string' || value.number.length < 1 || value.number.length > 64 ||
    (value.expiresOn !== null && (typeof value.expiresOn !== 'string' || !dateRe.test(value.expiresOn))) ||
    (value.state !== 'pending' && value.state !== 'verified' && value.state !== 'rejected') ||
    (value.reviewNote !== null && (typeof value.reviewNote !== 'string' || value.reviewNote.length > 240)) ||
    !storeId(value.revision) || !isTimestamp(value.updatedAt)) return invalid();
  return value as AssignmentDocument;
}
function parseDocPage(value: unknown): AssignmentDocumentPage {
  if (!record(value) || !Array.isArray(value.items) || value.items.length > 50 || typeof value.more !== 'boolean') return invalid();
  return { items: value.items.map(parseDoc), more: value.more };
}
function parseHold(value: unknown): RegisteredVehicleHold {
  if (!record(value) || !storeId(value.id) || !storeId(value.vehicleId) ||
    !storeId(value.identityRevision) || !storeId(value.revision) ||
    typeof value.active !== 'boolean' || typeof value.reason !== 'string' ||
    typeof value.returnConditions !== 'string' || !isTimestamp(value.placedAt) ||
    (value.releaseNote !== null && typeof value.releaseNote !== 'string') ||
    (value.releasedAt !== null && !isTimestamp(value.releasedAt))) return invalid();
  return value as RegisteredVehicleHold;
}
function parseHoldPage(value: unknown): RegisteredVehicleHoldPage {
  if (!record(value) || !Array.isArray(value.items) || value.items.length > 50 || typeof value.more !== 'boolean') return invalid();
  return { items: value.items.map(parseHold), more: value.more };
}
function parsePolicy(value: unknown, expected: VehicleServicePolicyService): VehicleServicePolicy {
  if (!record(value) || value.service !== expected || !nonnegativeMinor(value.version) ||
    (value.version === 0 ? value.policy !== null || value.publishedAt !== null :
      !record(value.policy) || !isTimestamp(value.publishedAt))) return invalid();
  if (value.policy !== null) {
    const policy = value.policy;
    if (!record(policy) || !Array.isArray(policy.vehicleTypes) || policy.vehicleTypes.length > 4 ||
      !policy.vehicleTypes.every(v => typeof v === 'string' && vehicleTypes.has(v)) ||
      !Array.isArray(policy.documents) || policy.documents.length > 3 ||
      !policy.documents.every(d => record(d) && typeof d.type === 'string' &&
        docTypes.has(d.type as AssignmentDocumentType) && typeof d.expiry === 'string' && expiryRules.has(d.expiry)) ||
      typeof policy.timeZone !== 'string' || !policy.timeZone.length || policy.timeZone.length > 80) return invalid();
    if (policy.rideClasses !== undefined) {
      if (expected !== 'ride' || !record(policy.rideClasses) ||
        !Object.entries(policy.rideClasses).every(([key, types]) => rideClasses.has(key) &&
          Array.isArray(types) && types.length <= 4 &&
          types.every(v => typeof v === 'string' && vehicleTypes.has(v)))) return invalid();
    }
  }
  return value as VehicleServicePolicy;
}

export function vehicleAssignmentOperations({ api, headers, writeHeaders, bounded }: ClientContext) {
  return {
    captainVehicleAssignmentContext: (s: Session) => bounded(async signal => {
      const r = await api.GET('/captain/vehicle-assignment-context', { signal, headers: headers(s) });
      return parseContext(result(r.response, r.data));
    }),
    captainAssignmentDocuments: (s: Session, query: { vehicleId?: number; before?: number } = {}) =>
      bounded(async signal => {
        if (query.vehicleId !== undefined) assertId(query.vehicleId);
        if (query.before !== undefined) assertId(query.before);
        const r = await api.GET('/captain/vehicle-assignment-documents', {
          signal, headers: headers(s), params: { query },
        });
        return parseDocPage(result(r.response, r.data));
      }),
    submitCaptainAssignmentDocument: (s: Session, body: SubmitAssignmentDocumentInput) =>
      bounded(async signal => {
        assertUuid(body.requestId);
        if (!docTypes.has(body.type)) bad();
        if ((body.vehicleId === null) !== (body.identityRevision === null)) bad();
        if (body.vehicleId !== null) assertId(body.vehicleId);
        if (body.identityRevision !== null) assertId(body.identityRevision);
        trimmedText(body.number, 64, 400);
        if (body.expiresOn !== null && !dateRe.test(body.expiresOn)) bad();
        assertRev(body.revision, true);
        const r = await api.POST('/captain/vehicle-assignment-documents', {
          signal, headers: writeHeaders(s), body,
        });
        return parseDoc(result(r.response, r.data));
      }),
    captainRegisteredVehicleHolds: (s: Session, vehicleId: number, before?: number) =>
      bounded(async signal => {
        assertId(vehicleId);
        if (before !== undefined) assertId(before);
        const r = await api.GET('/captain/vehicle-registry/{vehicleId}/assignment-holds', {
          signal, headers: headers(s),
          params: { path: { vehicleId }, query: before === undefined ? {} : { before } },
        });
        return parseHoldPage(result(r.response, r.data));
      }),
    operatorAssignmentDocuments: (s: Session, query: { captainPersonId?: number; vehicleId?: number; before?: number } = {}) =>
      bounded(async signal => {
        if (query.captainPersonId !== undefined) assertId(query.captainPersonId);
        if (query.vehicleId !== undefined) assertId(query.vehicleId);
        if (query.before !== undefined) assertId(query.before);
        const r = await api.GET('/operator/fleet/assignment-documents', {
          signal, headers: headers(s), params: { query },
        });
        return parseDocPage(result(r.response, r.data));
      }),
    reviewAssignmentDocument: (s: Session, documentId: number, body: ReviewAssignmentDocumentInput) =>
      bounded(async signal => {
        assertId(documentId);
        assertUuid(body.requestId);
        assertRev(body.revision);
        if (!decisions.has(body.decision)) bad();
        if (body.decision === 'rejected') trimmedText(body.note, 240, 400);
        const r = await api.POST('/operator/fleet/assignment-documents/{documentId}/review', {
          signal, headers: writeHeaders(s), params: { path: { documentId } }, body,
        });
        return parseDoc(result(r.response, r.data));
      }),
    operatorRegisteredVehicleHolds: (s: Session, vehicleId: number, before?: number) =>
      bounded(async signal => {
        assertId(vehicleId);
        if (before !== undefined) assertId(before);
        const r = await api.GET('/operator/fleet/registered-vehicle-holds/{vehicleId}', {
          signal, headers: headers(s),
          params: { path: { vehicleId }, query: before === undefined ? {} : { before } },
        });
        return parseHoldPage(result(r.response, r.data));
      }),
    placeRegisteredVehicleHold: (s: Session, body: PlaceRegisteredVehicleHoldInput) =>
      bounded(async signal => {
        assertUuid(body.requestId);
        assertId(body.vehicleId);
        assertId(body.identityRevision);
        trimmedText(body.reason, 500, 400);
        trimmedText(body.returnConditions, 500, 400);
        const r = await api.POST('/operator/fleet/registered-vehicle-holds', {
          signal, headers: writeHeaders(s), body,
        });
        return parseHold(result(r.response, r.data));
      }),
    releaseRegisteredVehicleHold: (s: Session, holdId: number, body: ReleaseRegisteredVehicleHoldInput) =>
      bounded(async signal => {
        assertId(holdId);
        assertUuid(body.requestId);
        assertRev(body.revision);
        trimmedText(body.note, 500, 400);
        const r = await api.POST('/operator/fleet/registered-vehicle-holds/{holdId}/release', {
          signal, headers: writeHeaders(s), params: { path: { holdId } }, body,
        });
        return parseHold(result(r.response, r.data));
      }),
    reconcileLegacyVehicleHold: (s: Session, holdId: number, body: ReconcileLegacyVehicleHoldInput) =>
      bounded(async signal => {
        assertId(holdId);
        assertUuid(body.requestId);
        assertId(body.vehicleId);
        assertId(body.identityRevision);
        trimmedText(body.note, 500, 400);
        const r = await api.POST('/operator/fleet/legacy-vehicle-holds/{holdId}/reconcile', {
          signal, headers: writeHeaders(s), params: { path: { holdId } }, body,
        });
        const data = result(r.response, r.data);
        if (!record(data) || !storeId(data.legacyHoldId) || !storeId(data.vehicleId) ||
          !storeId(data.identityRevision) || typeof data.note !== 'string' || !isTimestamp(data.reconciledAt)) {
          return invalid();
        }
        return data as LegacyVehicleHoldBinding;
      }),
    captainVehicleServicePolicy: (s: Session, service: VehicleServicePolicyService) =>
      bounded(async signal => {
        assertService(service);
        const r = await api.GET('/captain/vehicle-service-policies/{service}', {
          signal, headers: headers(s), params: { path: { service } },
        });
        return parsePolicy(result(r.response, r.data), service);
      }),
    operatorVehicleServicePolicy: (s: Session, service: VehicleServicePolicyService) =>
      bounded(async signal => {
        assertService(service);
        const r = await api.GET('/operator/fleet/vehicle-service-policies/{service}', {
          signal, headers: headers(s), params: { path: { service } },
        });
        return parsePolicy(result(r.response, r.data), service);
      }),
    publishVehicleServicePolicy: (s: Session, service: VehicleServicePolicyService, body: PublishVehicleServicePolicyInput) =>
      bounded(async signal => {
        assertService(service);
        assertUuid(body.requestId);
        assertRev(body.version, true);
        const r = await api.PUT('/operator/fleet/vehicle-service-policies/{service}', {
          signal, headers: writeHeaders(s), params: { path: { service } }, body,
        });
        return parsePolicy(result(r.response, r.data), service);
      }),
    vehicleAssignmentActivation: (s: Session) => bounded(async signal => {
      const r = await api.GET('/operator/fleet/vehicle-assignment/activation', {
        signal, headers: headers(s),
      });
      return parseActivation(result(r.response, r.data));
    }),
    activateVehicleAssignment: (s: Session, body: ActivateVehicleAssignmentInput) => bounded(async signal => {
      assertUuid(body.requestId);
      assertRev(body.revision);
      const r = await api.POST('/operator/fleet/vehicle-assignment/activation', {
        signal, headers: writeHeaders(s), body,
      });
      return parseActivation(result(r.response, r.data));
    }),
  };
}
