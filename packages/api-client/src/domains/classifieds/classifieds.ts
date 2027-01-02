import type { ClientContext } from "../../client-context";
import { ServiceError } from "../../service-error";
import type { Session } from "../identity/contracts";
import type {
  ClassifiedCategory,
  ClassifiedContactMethod,
  ClassifiedContactResponse,
  ClassifiedOperatorDecisionRequest,
  ClassifiedOperatorListing,
  ClassifiedOperatorListingPage,
  ClassifiedOperatorReportPage,
  ClassifiedOperatorResolveReportRequest,
  ClassifiedOperatorResolveReportResponse,
  ClassifiedOwnerListing,
  ClassifiedOwnerListingPage,
  ClassifiedPublicListing,
  ClassifiedPublicListingPage,
  ClassifiedReportRequest,
  ClassifiedReportResponse,
  ClassifiedSaveRequest,
  ClassifiedTransitionRequest,
} from "./contracts";

export interface ClassifiedListingFilters {
  categoryId?: number;
  cityId?: number;
  q?: string;
  minPrice?: number;
  maxPrice?: number;
  currency?: string;
  after?: number;
}

function fail(status = 502): never {
  throw new ServiceError(status);
}

function ensureNoPhoneLeak(item: unknown): void {
  if (item && typeof item === "object" && "contactPhone" in item) {
    fail(502);
  }
}

export function classifiedOperations(context: ClientContext) {
  const { api, headers, writeHeaders, bounded } = context;

  return {
    listClassifiedCategories: (): Promise<ClassifiedCategory[]> =>
      bounded(async (signal) => {
        const r = await api.GET("/classifieds/categories", {
          signal,
          cache: "no-store",
        });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data || !Array.isArray(r.data)) fail(503);
        return r.data;
      }),

    listPublicClassifiedListings: (
      filters: ClassifiedListingFilters = {},
    ): Promise<ClassifiedPublicListingPage> =>
      bounded(async (signal) => {
        const r = await api.GET("/classifieds/listings", {
          signal,
          cache: "no-store",
          params: { query: filters },
        });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data || !Array.isArray(r.data.items)) fail(503);
        for (const item of r.data.items) ensureNoPhoneLeak(item);
        return r.data;
      }),

    getPublicClassifiedListing: (
      id: number,
    ): Promise<ClassifiedPublicListing> =>
      bounded(async (signal) => {
        const r = await api.GET("/classifieds/listings/{id}", {
          signal,
          cache: "no-store",
          params: { path: { id } },
        });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data) fail(503);
        ensureNoPhoneLeak(r.data);
        return r.data;
      }),

    revealClassifiedListingContact: (
      session: Session,
      id: number,
      method: ClassifiedContactMethod,
    ): Promise<ClassifiedContactResponse> =>
      bounded(async (signal) => {
        const r = await api.POST("/classifieds/listings/{id}/contact", {
          signal,
          headers: writeHeaders(session),
          params: { path: { id } },
          body: { method },
        });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data) fail(503);
        return r.data;
      }),

    reportClassifiedListing: (
      session: Session,
      id: number,
      body: ClassifiedReportRequest,
    ): Promise<ClassifiedReportResponse> =>
      bounded(async (signal) => {
        const r = await api.POST("/classifieds/listings/{id}/report", {
          signal,
          headers: writeHeaders(session),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data) fail(503);
        return r.data;
      }),

    listMyClassifiedListings: (
      session: Session,
      after?: number,
    ): Promise<ClassifiedOwnerListingPage> =>
      bounded(async (signal) => {
        const r = await api.GET("/me/classifieds", {
          signal,
          cache: "no-store",
          headers: headers(session),
          params: { query: after !== undefined ? { after } : {} },
        });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data || !Array.isArray(r.data.items)) fail(503);
        return r.data;
      }),

    createMyClassifiedListing: (
      session: Session,
      body: ClassifiedSaveRequest,
    ): Promise<ClassifiedOwnerListing> =>
      bounded(async (signal) => {
        const r = await api.POST("/me/classifieds", {
          signal,
          headers: writeHeaders(session),
          body,
        });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data) fail(503);
        return r.data;
      }),

    updateMyClassifiedListing: (
      session: Session,
      id: number,
      body: ClassifiedSaveRequest,
    ): Promise<ClassifiedOwnerListing> =>
      bounded(async (signal) => {
        const r = await api.PUT("/me/classifieds/{id}", {
          signal,
          headers: writeHeaders(session),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data) fail(503);
        return r.data;
      }),

    transitionMyClassifiedListing: (
      session: Session,
      id: number,
      body: ClassifiedTransitionRequest,
    ): Promise<ClassifiedOwnerListing> =>
      bounded(async (signal) => {
        const r = await api.POST("/me/classifieds/{id}/transition", {
          signal,
          headers: writeHeaders(session),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data) fail(503);
        return r.data;
      }),

    listOperatorClassifiedListings: (
      session: Session,
      params: { state?: string; after?: number } = {},
    ): Promise<ClassifiedOperatorListingPage> =>
      bounded(async (signal) => {
        const r = await api.GET("/operator/classifieds", {
          signal,
          cache: "no-store",
          headers: headers(session),
          params: { query: params },
        });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data || !Array.isArray(r.data.items)) fail(503);
        for (const item of r.data.items) ensureNoPhoneLeak(item);
        return r.data;
      }),

    decideOperatorClassifiedListing: (
      session: Session,
      id: number,
      body: ClassifiedOperatorDecisionRequest,
    ): Promise<ClassifiedOperatorListing> =>
      bounded(async (signal) => {
        const r = await api.POST("/operator/classifieds/{id}/decision", {
          signal,
          headers: writeHeaders(session),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data) fail(503);
        return r.data;
      }),

    listOperatorClassifiedReports: (
      session: Session,
      params: { state?: string; after?: number } = {},
    ): Promise<ClassifiedOperatorReportPage> =>
      bounded(async (signal) => {
        const r = await api.GET("/operator/classifieds/reports", {
          signal,
          cache: "no-store",
          headers: headers(session),
          params: { query: params },
        });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data || !Array.isArray(r.data.items)) fail(503);
        return r.data;
      }),

    resolveOperatorClassifiedReport: (
      session: Session,
      id: number,
      body: ClassifiedOperatorResolveReportRequest,
    ): Promise<ClassifiedOperatorResolveReportResponse> =>
      bounded(async (signal) => {
        const r = await api.POST("/operator/classifieds/reports/{id}/resolve", {
          signal,
          headers: writeHeaders(session),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) fail(r.response.status);
        if (!r.data) fail(503);
        return r.data;
      }),
  };
}
