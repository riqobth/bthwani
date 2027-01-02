import type { ClientContext } from "../../client-context";
import type { components } from "../../generated/api.generated.ts";
import { ServiceError } from "../../service-error";
import { record, storeId } from "../../validation/primitives";
import type { Session } from "../identity/contracts";

export type DiscoveryReelOrigin = components["schemas"]["DiscoveryReelOrigin"];
export type DiscoveryReelTargetType = components["schemas"]["DiscoveryReelTargetType"];
export type DiscoveryReelStatus = components["schemas"]["DiscoveryReelStatus"];
export type DiscoveryReelReviewAction = components["schemas"]["DiscoveryReelReviewAction"];
export type PublicDiscoveryReel = components["schemas"]["PublicDiscoveryReel"];
export type ManagedDiscoveryReel = components["schemas"]["ManagedDiscoveryReel"];
export type CreateOperatorReelInput = components["schemas"]["CreateOperatorReelBody"];
export type ReviewOperatorReelInput = components["schemas"]["ReviewOperatorReelBody"];
export type SubmitStoreReelInput = components["schemas"]["SubmitStoreReelBody"];

const origins = new Set<string>(["operator", "merchant"]);
const targetTypes = new Set<string>(["store", "product", "offer", "reservation_offer"]);
const merchantTargetTypes = new Set<string>(["store", "product", "offer"]);
const statuses = new Set<string>(["draft", "pending_review", "published", "rejected", "taken_down"]);
const reviewActions = new Set<string>(["publish", "reject", "take_down", "update_placement"]);
const hexSha = /^[0-9a-f]{64}$/;

export function parsePublicDiscoveryReel(value: unknown): PublicDiscoveryReel {
  if (!record(value)) throw new ServiceError(503);
  if (
    !storeId(value.id) ||
    typeof value.origin !== "string" || !origins.has(value.origin) ||
    !storeId(value.storeId) ||
    typeof value.storeName !== "string" ||
    typeof value.targetType !== "string" || !targetTypes.has(value.targetType) ||
    !storeId(value.targetId) ||
    typeof value.title !== "string" ||
    (value.description !== null && typeof value.description !== "string") ||
    typeof value.videoSha256 !== "string" || !hexSha.test(value.videoSha256) ||
    (value.coverSha256 !== null && (typeof value.coverSha256 !== "string" || !hexSha.test(value.coverSha256))) ||
    typeof value.status !== "string" || !statuses.has(value.status) ||
    typeof value.sortOrder !== "number" || !Number.isInteger(value.sortOrder) ||
    (value.startsAt !== null && typeof value.startsAt !== "string") ||
    (value.endsAt !== null && typeof value.endsAt !== "string") ||
    (value.publishedAt !== null && typeof value.publishedAt !== "string") ||
    typeof value.createdAt !== "string" ||
    typeof value.updatedAt !== "string"
  ) {
    throw new ServiceError(503);
  }
  return value as PublicDiscoveryReel;
}

export function parseManagedDiscoveryReel(value: unknown): ManagedDiscoveryReel {
  const pub = parsePublicDiscoveryReel(value);
  if (!record(value)) throw new ServiceError(503);
  if (
    typeof value.rightsReference !== "string" ||
    typeof value.rightsConfirmed !== "boolean" ||
    !storeId(value.submittedByPersonId) ||
    (value.reviewedByPersonId !== null && !storeId(value.reviewedByPersonId)) ||
    (value.reviewedAt !== null && typeof value.reviewedAt !== "string") ||
    (value.reviewNote !== null && typeof value.reviewNote !== "string") ||
    typeof value.revision !== "number" || !Number.isInteger(value.revision) || value.revision < 1 ||
    typeof value.destinationEligible !== "boolean" ||
    (value.reservationOfferTitle !== null && typeof value.reservationOfferTitle !== "string")
  ) {
    throw new ServiceError(503);
  }
  return { ...pub, ...value } as ManagedDiscoveryReel;
}

export function reelOperations(context: ClientContext) {
  const { api, apiUrl, headers, writeHeaders, bounded } = context;
  return {
    publishedReelVideoUrl: (id: number, digest: string) =>
      `${apiUrl}/content/reels/${id}/video/${digest}`,
    publishedReelCoverUrl: (id: number, digest: string) =>
      `${apiUrl}/content/reels/${id}/cover/${digest}`,
    operatorReelVideoUrl: (id: number, digest: string) =>
      `${apiUrl}/operator/content/reels/${id}/video/${digest}`,
    listPublishedReels: (requestedTargetTypes: DiscoveryReelTargetType[], limit = 20) =>
      bounded(async (signal) => {
        if (!Number.isInteger(limit) || limit < 1 || limit > 50 || !requestedTargetTypes.length ||
          new Set(requestedTargetTypes).size !== requestedTargetTypes.length || requestedTargetTypes.some((type) => !targetTypes.has(type))) throw new ServiceError(400);
        const r = await api.GET("/content/reels", { signal, params: { query: { limit, targetTypes: requestedTargetTypes } } });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parsePublicDiscoveryReel);
      }),
    listOperatorReels: (s: Session, status?: DiscoveryReelStatus, limit = 50, before?: number, service?: 'shopping' | 'reservations') =>
      bounded(async (signal) => {
        if ((status !== undefined && !statuses.has(status)) || (service !== undefined && service !== 'shopping' && service !== 'reservations') || !Number.isInteger(limit) || limit < 1 || limit > 100 || (before !== undefined && !storeId(before))) {
          throw new ServiceError(400);
        }
        const r = await api.GET("/operator/content/reels", {
          signal,
          headers: headers(s),
          params: { query: { status, limit, before, ...(service ? { service } : {}) } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        const rows = r.data.map(parseManagedDiscoveryReel);
        if (service && rows.some(row => (row.targetType === 'reservation_offer') !== (service === 'reservations'))) throw new ServiceError(503);
        return rows;
      }),
    createOperatorReel: (s: Session, body: CreateOperatorReelInput) =>
      bounded(async (signal) => {
        if (!storeId(body.storeId) || !targetTypes.has(body.targetType) || !storeId(body.targetId) || !body.rightsConfirmed) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/operator/content/reels", {
          signal,
          headers: writeHeaders(s),
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseManagedDiscoveryReel(r.data);
      }),
    reviewOperatorReel: (s: Session, id: number, body: ReviewOperatorReelInput) =>
      bounded(async (signal) => {
        if (
          !storeId(id) ||
          !Number.isInteger(body.expectedRevision) || body.expectedRevision < 1 ||
          !reviewActions.has(body.action) ||
          (body.action === "reject" && !body.note?.trim())
        ) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/operator/content/reels/{id}/review", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseManagedDiscoveryReel(r.data);
      }),
    listStoreReels: (s: Session, id: number) =>
      bounded(async (signal) => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/reels", {
          signal,
          headers: headers(s),
          params: { path: { id } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseManagedDiscoveryReel);
      }),
    submitStoreReel: (s: Session, id: number, body: SubmitStoreReelInput) =>
      bounded(async (signal) => {
        if (!storeId(id) || !merchantTargetTypes.has(body.targetType) || !storeId(body.targetId) || !body.rightsConfirmed) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/stores/{id}/reels", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseManagedDiscoveryReel(r.data);
      }),
  };
}
