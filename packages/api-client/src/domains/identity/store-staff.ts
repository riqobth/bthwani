import type { ClientContext } from "../../client-context";
import type {GrantStoreStaffInput,RevokeStoreStaffInput,Session,StoreStaffGrant} from './contracts';
import { ServiceError } from "../../service-error";
import { storeId } from "../../validation/primitives";

const roles = new Set(["manager", "orders", "catalog"]);

function parseGrant(value: unknown): StoreStaffGrant {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    throw new ServiceError(503);
  }
  const r = value as Record<string, unknown>;
  if (
    !storeId(r.storeId) ||
    !storeId(r.personId) ||
    !storeId(r.grantedBy) ||
    !storeId(r.revision) ||
    typeof r.role !== "string" ||
    !roles.has(r.role) ||
    typeof r.active !== "boolean" ||
    typeof r.createdAt !== "string" ||
    typeof r.updatedAt !== "string"
  ) {
    throw new ServiceError(503);
  }
  return value as StoreStaffGrant;
}

export function storeStaffOperations(context: ClientContext) {
  const { api, headers, bounded } = context;
  return {
    storeStaff: (s: Session, id: number) =>
      bounded(async (signal): Promise<StoreStaffGrant[]> => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/staff", {
          signal,
          headers: headers(s),
          params: { path: { id } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseGrant);
      }),
    grantStoreStaff: (s: Session, id: number, body: GrantStoreStaffInput) =>
      bounded(async (signal): Promise<StoreStaffGrant> => {
        if (!storeId(id) || !storeId(body.personId) || !roles.has(body.role) ||
            !Number.isSafeInteger(body.expectedRevision) || body.expectedRevision < 0) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/stores/{id}/staff", {
          signal,
          headers: headers(s),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseGrant(r.data);
      }),
    revokeStoreStaff: (
      s: Session,
      id: number,
      personId: number,
      body: RevokeStoreStaffInput,
    ) =>
      bounded(async (signal): Promise<StoreStaffGrant> => {
        if (!storeId(id) || !storeId(personId) || !storeId(body.revision)) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/stores/{id}/staff/{personId}/revoke", {
          signal,
          headers: headers(s),
          params: { path: { id, personId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseGrant(r.data);
      }),
  };
}
