import type { ClientContext } from "../../client-context";
import type {Session} from '../identity/contracts';
import type { components } from "../../generated/api.generated.ts";
import { ServiceError } from "../../service-error";
import { record, storeId } from "../../validation/primitives";
import { validCatalogBase64 } from "../catalog/catalog-images";

export type StoreMediaState = components["schemas"]["StoreMediaState"];
export type StoreMediaRevision = components["schemas"]["StoreMediaRevision"];
export type StoreMediaChange = components["schemas"]["StoreMediaChange"];
export type PublicStoreMedia = components["schemas"]["PublicStoreMedia"];
export type StoreMediaKind = "logo" | "cover";
const digest = /^[0-9a-f]{64}$/;
const revision = /^(0|[1-9][0-9]{0,18})$/;
function asset(value: unknown, draft: boolean): boolean {
  if (value === null) return true;
  if (
    !record(value) ||
    typeof value.digest !== "string" ||
    !digest.test(value.digest) ||
    typeof value.alt !== "string" ||
    !value.alt.trim() ||
    value.alt.length > 120
  )
    return false;
  return draft
    ? typeof value.rightsReference === "string" &&
        !!value.rightsReference.trim() &&
        value.rightsReference.length <= 240 &&
        validCatalogBase64(value.preview) &&
        Object.keys(value).length === 4
    : Object.keys(value).length === 2;
}
function state(value: unknown): StoreMediaState {
  if (
    !record(value) ||
    typeof value.revision !== "string" ||
    !revision.test(value.revision) ||
    typeof value.state !== "string" ||
    !["draft", "submitted", "published"].includes(value.state) ||
    (value.publishedRevision !== null &&
      (typeof value.publishedRevision !== "string" ||
        !revision.test(value.publishedRevision))) ||
    !Array.isArray(value.history) ||
    !value.history.every((v) => typeof v === "string" && revision.test(v)) ||
    !record(value.draft) ||
    Object.keys(value.draft).length !== 2 ||
    !asset(value.draft.logo, true) ||
    !asset(value.draft.cover, true)
  )
    throw new ServiceError(503);
  return value as StoreMediaState;
}
export function storeMediaOperations({
  api,
  apiUrl,
  headers,
  writeHeaders,
  bounded,
}: ClientContext) {
  return {
    storeMediaRevision: (session: Session, id: number, version: string) =>
      bounded(async (signal) => {
        if (!storeId(id) || !revision.test(version) || version === "0")
          throw new ServiceError(400);
        const r = await api.GET("/operator/stores/{id}/media/{revision}", {
          signal,
          headers: headers(session),
          params: { path: { id, revision: version } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const v: unknown = r.data;
        if (
          !record(v) ||
          Object.keys(v).length !== 2 ||
          v.revision !== version ||
          !record(v.draft) ||
          Object.keys(v.draft).length !== 2 ||
          !asset(v.draft.logo, true) ||
          !asset(v.draft.cover, true)
        )
          throw new ServiceError(503);
        return v as StoreMediaRevision;
      }),
    storeMedia: (session: Session, id: number, operator = false) =>
      bounded(async (signal) => {
        if (!storeId(id)) throw new ServiceError(400);
        const opts = {
          signal,
          headers: headers(session),
          params: { path: { id } },
        };
        const r = operator
          ? await api.GET("/operator/stores/{id}/media", opts)
          : await api.GET("/stores/{id}/media", opts);
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return state(r.data);
      }),
    changeStoreMedia: (
      session: Session,
      id: number,
      body: StoreMediaChange,
      operator = false,
    ) =>
      bounded(async (signal) => {
        if (
          !storeId(id) ||
          !revision.test(body.revision) ||
          ![
            "upload",
            "remove",
            "submit",
            "publish",
            "return",
            "restore",
          ].includes(body.command) ||
          (!operator &&
            ["publish", "return", "restore"].includes(body.command)) ||
          (operator && ["upload", "remove", "submit"].includes(body.command)) ||
          (body.command === "upload" &&
            (!validCatalogBase64(body.base64) ||
              !body.rightsConfirmed ||
              !body.alt?.trim() ||
              !body.rightsReference?.trim() ||
              !["logo", "cover"].includes(body.kind ?? "")))
        )
          throw new ServiceError(400);
        const opts = {
          signal,
          headers: writeHeaders(session),
          params: { path: { id } },
          body,
        };
        const r = operator
          ? await api.POST("/operator/stores/{id}/media", opts)
          : await api.POST("/stores/{id}/media", opts);
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const next = state(r.data);
        if (BigInt(next.revision) !== BigInt(body.revision) + 1n)
          throw new ServiceError(503);
        return next;
      }),
    publicStoreMedia: (ids: number[]) =>
      bounded(async (signal) => {
        if (ids.length === 0) return [];
        if (
          ids.length > 50 ||
          ids.some((id) => !storeId(id)) ||
          new Set(ids).size !== ids.length
        )
          throw new ServiceError(400);
        const r = await api.GET("/store-media/public/{ids}", {
          signal,
          params: { path: { ids: ids.join(",") } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const rows = r.data;
        if (
          !Array.isArray(rows) ||
          rows.length > ids.length ||
          rows.some(
            (v) =>
              !record(v) ||
              !storeId(v.storeId) ||
              !ids.includes(v.storeId) ||
              !asset(v.logo, false) ||
              !asset(v.cover, false) ||
              Object.keys(v).length !== 3,
          ) ||
          new Set(rows.map((v) => v.storeId)).size !== rows.length
        )
          throw new ServiceError(503);
        return rows;
      }),
    storeMediaImageUri: (id: number, kind: StoreMediaKind, version: string) => {
      if (
        !storeId(id) ||
        !["logo", "cover"].includes(kind) ||
        !digest.test(version)
      )
        throw new ServiceError(400);
      return `${apiUrl}/store-media/${id}/${kind}/${version}`;
    },
  };
}
