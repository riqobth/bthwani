import type { ClientContext } from "../../client-context";
import type {DraftProfile,SetStoreAvailabilityInput,StoreAvailability,StoreBranchInput,StoreDraft,StoreReviewDecision,BranchPickupPreviewInput,BranchPickupPreview,StoreAreaPreviewInput,StoreAreaPreview,StoreSchedulePreviewInput,StoreSchedulePreview} from './contracts';
import type {Session} from '../identity/contracts';
import type { components } from "../../generated/api.generated.ts";
import type {StoreDiscoveryLocationInput,StoreBusinessLinks,StoreBusinessLinkInput,RelatedPublicStore} from './contracts';
import {parseStoreDiscoveryLocation,validStoreDiscoveryLocationInput,validLocationReviewReason} from "./store-discovery-location-validation";
import { ServiceError } from "../../service-error";
import {
parseStoreBranch,
parseStoreBranches,
validateStoreBranchInput,
} from "./branches-validation";
import {
isNonNilUuid,
storeId,
validDraftText,
} from "../../validation/primitives";
import {
isValidScheduleClosureDates,
isValidServiceAreaIds,
isValidWeeklyHours,
validStoreAvailabilityInput,
parseProfile,
parseStore,
parseStoreAvailability,
parseStoreSubmission,
parseStoreSubmissions,
sameWeeklyHours,
} from "./stores-validation";
function parsePublicationConsent(value: unknown): {allowed:boolean|null;revision:string} {
  if (!value || typeof value !== "object") throw new ServiceError(502);
  const row = value as Record<string, unknown>;
  if ((row.allowed !== null && typeof row.allowed !== "boolean") ||
      typeof row.revision !== "string" ||
      !/^[1-9][0-9]*$/.test(row.revision)) throw new ServiceError(502);
  return { allowed: row.allowed as boolean | null, revision: row.revision };
}
export function storesOperations(context: ClientContext) {
  const { api, headers, contexts, writeHeaders, bounded } = context;
  return {
    storeIntakeReadiness:(s:Session,id:number)=>bounded(async signal=>{
      if(!storeId(id))throw new ServiceError(400);
      const r=await api.GET('/stores/{id}/intake-readiness',{signal,cache:'no-store',headers:headers(s),params:{path:{id}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const v=r.data;
      if(!v||Object.keys(v).length!==8||v.storeId!==id||
        typeof v.suspended!=='boolean'||typeof v.contactOnly!=='boolean'||
        (v.marketplace!==null&&typeof v.marketplace!=='boolean')||typeof v.enabled!=='boolean'||typeof v.saleable!=='boolean'||
        typeof v.orderable!=='boolean'||typeof v.asOf!=='string'||!Number.isFinite(Date.parse(v.asOf))||
        v.orderable&&(!v.saleable||!v.enabled||v.suspended||v.contactOnly)||v.saleable&&!v.enabled)throw new ServiceError(503);
      return v;
    }),
    storeBusinessLinks:(s:Session,id:number,after=0)=>bounded(async signal=>{
      if(!storeId(id)||!Number.isSafeInteger(after)||after<0)throw new ServiceError(400);
      const r=await api.GET('/stores/{id}/business-links',{signal,headers:headers(s),params:{path:{id},query:{after}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const v=r.data;
      if(!v||! /^(0|[1-9][0-9]*)$/.test(v.revision)||typeof v.linked!=='boolean'||typeof v.published!=='boolean'||
       !Array.isArray(v.members)||v.members.length>19||!Array.isArray(v.candidates)||v.candidates.length>30||
       [...v.members,...v.candidates].some(x=>!storeId(x.id)||x.id===id||typeof x.name!=='string')||
       (v.next!==null&&(!storeId(v.next)||v.next<=after)))throw new ServiceError(503);
      return v as StoreBusinessLinks;
    }),
    changeStoreBusinessLink:(s:Session,id:number,body:StoreBusinessLinkInput)=>bounded(async signal=>{
      if(!storeId(id)||!isNonNilUuid(body.requestId)||!/^(0|[1-9][0-9]*)$/.test(body.expectedRevision)||
       (body.action!=='link'&&body.action!=='unlink')||
       (body.action==='link'&&(!storeId(body.otherStoreId)||body.otherStoreId===id))||
       (body.action==='unlink'&&body.otherStoreId!==undefined))throw new ServiceError(400);
      const r=await api.POST('/stores/{id}/business-links',{signal,headers:writeHeaders(s),params:{path:{id}},body});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      if(!r.data||!/^(0|[1-9][0-9]*)$/.test(r.data.revision))throw new ServiceError(503);
      return r.data;
    }),
    relatedPublicStores:(id:number)=>bounded(async signal=>{
      if(!storeId(id))throw new ServiceError(400);
      const r=await api.GET('/public/stores/{id}/related-stores',{signal,params:{path:{id}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      if(!Array.isArray(r.data)||r.data.length>20||new Set(r.data.map(x=>x.id)).size!==r.data.length||
       r.data.some(x=>!storeId(x.id)||typeof x.name!=='string'||typeof x.city!=='string'||
        [x.acceptingOrders,x.pickupEnabled,x.deliveryEnabled,x.hasDeliveryAreas,x.scheduleEnabled,x.openNow].some(v=>typeof v!=='boolean')||
        !Array.isArray(x.serviceAreaIds)||x.serviceAreaIds.some(id=>!storeId(id))||
        (x.location!==null&&(!x.location||!Number.isFinite(x.location.latitude)||!Number.isFinite(x.location.longitude)||
         Math.abs(x.location.latitude)>90||Math.abs(x.location.longitude)>180))))throw new ServiceError(503);
      return r.data as RelatedPublicStore[];
    }),
    storeDiscoveryLocation:(s:Session,id:number)=>bounded(async signal=>{
      if(!storeId(id))throw new ServiceError(400);
      const r=await api.GET('/stores/{id}/discovery-location',{signal,headers:writeHeaders(s),params:{path:{id}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const result=parseStoreDiscoveryLocation(r.data);
      if(result.reviews!==undefined)throw new ServiceError(503);
      return result;
    }),
    setStoreDiscoveryLocation:(s:Session,id:number,body:StoreDiscoveryLocationInput)=>bounded(async signal=>{
      if(!storeId(id)||!validStoreDiscoveryLocationInput(body))throw new ServiceError(400);
      const r=await api.PUT('/stores/{id}/discovery-location',{signal,headers:writeHeaders(s),params:{path:{id}},body});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const result=parseStoreDiscoveryLocation(r.data);
      const matchesPublished=result.latitude===body.latitude&&result.longitude===body.longitude&&
       (body.latitude!==null||result.pendingLatitude==null&&result.pendingLongitude==null);
      const matchesPending=body.latitude!==null&&result.pendingLatitude===body.latitude&&result.pendingLongitude===body.longitude;
      if(result.reviews!==undefined)throw new ServiceError(503);
      if(result.profileRevision!==body.profileRevision||(!matchesPublished&&!matchesPending)||
       (result.revision!==body.revision&&result.revision!==String(BigInt(body.revision)+BigInt(1))))throw new ServiceError(503);
      return result;
    }),
    operatorStoreDiscoveryLocation:(s:Session,id:number,beforeReviewRevision?:string)=>bounded(async signal=>{
      if(!storeId(id)||beforeReviewRevision!==undefined&&!/^[1-9][0-9]*$/.test(beforeReviewRevision))throw new ServiceError(400);
      const r=await api.GET('/operator/stores/{id}/discovery-location',{signal,headers:writeHeaders(s),
       params:{path:{id},query:{beforeReviewRevision}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const result=parseStoreDiscoveryLocation(r.data);
      if(!result.reviews||result.reviews.some(review=>review.storeId!==id||
       beforeReviewRevision!==undefined&&BigInt(review.beforeRevision)>=BigInt(beforeReviewRevision)))throw new ServiceError(503);
      return result;
    }),
    reviewOperatorStoreDiscoveryLocation:(s:Session,id:number,body:{revision:string;approve:boolean;reason:string})=>bounded(async signal=>{
      if(!storeId(id)||!/^[1-9][0-9]*$/.test(body.revision)||typeof body.approve!=='boolean'||
       !validLocationReviewReason(body.reason))throw new ServiceError(400);
      const r=await api.POST('/operator/stores/{id}/discovery-location/review',{signal,headers:writeHeaders(s),params:{path:{id}},body});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const result=parseStoreDiscoveryLocation(r.data);
      if(!result.reviews?.some(review=>review.storeId===id&&review.beforeRevision===body.revision&&
       review.decision===(body.approve?'approved':'rejected')&&review.reason===body.reason))throw new ServiceError(503);
      return result;
    }),
    marketplaceConsent: (s: Session, id: number) =>
      bounded(async (signal) => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/marketplace-consent", {
          signal, headers: writeHeaders(s), params: { path: { id } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parsePublicationConsent(r.data);
      }),
    setMarketplaceConsent: (s: Session, id: number, body: { allowed: boolean; revision: string }) =>
      bounded(async (signal) => {
        if (!storeId(id) || !/^[1-9][0-9]*$/.test(body.revision)) throw new ServiceError(400);
        const r = await api.PUT("/stores/{id}/marketplace-consent", {
          signal, headers: writeHeaders(s), params: { path: { id } }, body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parsePublicationConsent(r.data);
      }),
    storeSearchIndexing: (s: Session, id: number) =>
      bounded(async (signal) => {
        if (!storeId(id)) throw new ServiceError(400);
        const r=await api.GET("/stores/{id}/search-indexing", {
          signal, headers: writeHeaders(s), params: { path: { id } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const result=parsePublicationConsent(r.data);
        if (result.allowed===null) throw new ServiceError(502);
        return {allowed:result.allowed,revision:result.revision};
      }),
    setStoreSearchIndexing: (s: Session, id: number, body: {allowed:boolean;revision:string}) =>
      bounded(async (signal) => {
        if (!storeId(id) || !/^[1-9][0-9]*$/.test(body.revision)) throw new ServiceError(400);
        const r=await api.PUT("/stores/{id}/search-indexing", {
          signal, headers: writeHeaders(s), params: { path: { id } }, body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const result=parsePublicationConsent(r.data);
        if (result.allowed===null) throw new ServiceError(502);
        return {allowed:result.allowed,revision:result.revision};
      }),
    profile: (s: Session, id: number) =>
      bounded(async (signal) => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/draft", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseProfile(r.data);
      }),
    saveProfile: (s: Session, id: number, body: DraftProfile) =>
      bounded(async (signal) => {
        if (!storeId(id)||(body.categoryId!==null&&!storeId(body.categoryId))||(body.stage==='submitted'&&body.categoryId===null)) throw new ServiceError(400);
        if (
          ![body.name, body.city, body.address].every(
            validDraftText,
          )
        )
          throw new ServiceError(400);
        const r = await api.PUT("/stores/{id}/draft", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
          body:{name:body.name,city:body.city,address:body.address,categoryId:body.categoryId,stage:body.stage,revision:body.revision,latitude:body.latitude,longitude:body.longitude,publishLocation:body.publishLocation},
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const saved = parseProfile(r.data);
        if (
          saved.revision === body.revision ||
          saved.stage !== body.stage ||
          saved.name !== body.name ||
          saved.city !== body.city ||
          saved.address !== body.address ||
          saved.categoryId !== body.categoryId || saved.latitude !== body.latitude || saved.longitude !== body.longitude || saved.publishLocation !== body.publishLocation
        )
          throw new ServiceError(503);
        return saved;
      }),
    createDraft: (s: Session, body: StoreDraft) =>
      bounded(async (signal) => {
        if (!validDraftText(body.name)) throw new ServiceError(400);
        const r = await api.POST("/stores", {
          signal,
          headers: writeHeaders(s),
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const store = parseStore(r.data);
        if (store.name !== body.name) throw new ServiceError(503);
        return store;
      }),
    availability: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET("/captain/availability", {
          signal,
          headers: writeHeaders(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const value = r.data;
        if (
          !value ||
          Object.keys(value).length !== 4 ||
          !["delivery", "passenger", "unassigned"].includes(value.service) ||
          !["none", "delivery", "passenger"].includes(value.requestedService) ||
          typeof value.revision !== "string" ||
          !/^[1-9][0-9]{0,18}$/.test(value.revision) ||
          !Number.isSafeInteger(value.remainingSeconds) ||
          value.remainingSeconds < 0
        )
          throw new ServiceError(503);
        return value;
      }),
    requestCaptainService: (s: Session, service: "delivery" | "passenger") =>
      bounded(async (signal) => {
        if (service !== "delivery" && service !== "passenger")
          throw new ServiceError(400);
        const r = await api.PUT("/captain/service-request", {
          signal,
          headers: writeHeaders(s),
          body: { service },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (r.data?.service !== service || Object.keys(r.data).length !== 1)
          throw new ServiceError(503);
        return r.data;
      }),
    setAvailability: (
      s: Session,
      body: components["schemas"]["AvailabilityInput"],
    ) =>
      bounded(async (signal) => {
        if (
          !contexts.has(s) ||
          !Number.isInteger(body.minutes) ||
          body.minutes < 0 ||
          body.minutes > 1440 ||
          !/^[1-9][0-9]{0,18}$/.test(body.revision)
        )
          throw new ServiceError(400);
        const r = await api.PUT("/captain/availability", {
          signal,
          headers: writeHeaders(s),
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (r.data?.revision !== String(BigInt(body.revision) + BigInt(1)))
          throw new ServiceError(503);
      }),
    storeBranches: (s: Session, id: number) =>
      bounded(async (signal) => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/branches", {
          signal,
          headers: headers(s),
          params: { path: { id } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseStoreBranches(r.data, id);
      }),
    saveStoreBranch: (
      s: Session,
      id: number,
      branchId: string,
      input: StoreBranchInput,
    ) =>
      bounded(async (signal) => {
        if (!storeId(id) || !isNonNilUuid(branchId))
          throw new ServiceError(400);
        const body = validateStoreBranchInput(input);
        const r = await api.PUT("/stores/{id}/branches/{branchId}", {
          signal,
          headers: headers(s),
          params: { path: { id, branchId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const saved = parseStoreBranch(r.data, id);
        if (
          saved.id !== branchId.toLowerCase() ||
          saved.name !== body.name ||
          saved.address !== body.address ||
          saved.serviceAreaId !== body.serviceAreaId ||
          saved.enabled !== body.enabled ||
          (body.pickupPublic !== undefined &&
            saved.pickupPublic !== body.pickupPublic) ||
          (saved.revision !== body.revision &&
            saved.revision !== String(BigInt(body.revision) + BigInt(1)))
        )
          throw new ServiceError(503);
        return saved;
      }),
    previewBranchPickup: (s:Session,id:number,body:BranchPickupPreviewInput):Promise<BranchPickupPreview> =>
      bounded(async(signal)=>{
        if(!storeId(id)||!isNonNilUuid(body.branchId)||!storeId(body.serviceAreaId)||
          typeof body.enabled!=='boolean'||typeof body.pickupPublic!=='boolean')throw new ServiceError(400);
        const r=await api.POST('/stores/{id}/branch-pickup-preview',{signal,headers:writeHeaders(s),params:{path:{id}},body});
        if(!r.response.ok)throw new ServiceError(r.response.status);
        const v=r.data;
        if(!v||typeof v.storePublished!=='boolean'||typeof v.pickupEnabled!=='boolean'||
          typeof v.areaActive!=='boolean'||typeof v.savedListed!=='boolean'||typeof v.proposedListed!=='boolean'||
          typeof v.revision!=='string'||!/^(0|[1-9][0-9]*)$/.test(v.revision)||Object.keys(v).length!==6||
          (v.proposedListed&&(!v.storePublished||!v.pickupEnabled||!v.areaActive||!body.enabled||!body.pickupPublic)))
          throw new ServiceError(503);
        return v;
      }),
    previewStoreArea: (s:Session,id:number,body:StoreAreaPreviewInput):Promise<StoreAreaPreview> =>
      bounded(async(signal)=>{
        if(!storeId(id)||!storeId(body.serviceAreaId)||!isValidServiceAreaIds(body.serviceAreaIds))throw new ServiceError(400);
        const r=await api.POST('/stores/{id}/area-preview',{signal,headers:writeHeaders(s),params:{path:{id}},body});
        if(!r.response.ok)throw new ServiceError(r.response.status);
        const v=r.data;
        if(!v||typeof v.areaActive!=='boolean'||typeof v.savedCovered!=='boolean'||
          typeof v.proposedCovered!=='boolean'||typeof v.proposalValid!=='boolean'||
          typeof v.revision!=='string'||!/^[1-9][0-9]*$/.test(v.revision)||Object.keys(v).length!==5||
          (!v.areaActive&&(v.savedCovered||v.proposedCovered)))throw new ServiceError(503);
        return v;
      }),
    previewStoreSchedule: (s:Session,id:number,body:StoreSchedulePreviewInput):Promise<StoreSchedulePreview> =>
      bounded(async(signal)=>{
        if(!storeId(id)||typeof body.scheduleEnabled!=='boolean'||!isValidWeeklyHours(body.weeklyHours)||
          !isValidScheduleClosureDates(body.closedDates)||typeof body.instant!=='string'||
          !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/.test(body.instant)||
          !Number.isFinite(Date.parse(body.instant))||new Date(body.instant).toISOString()!==body.instant.replace('Z','.000Z'))
          throw new ServiceError(400);
        const r=await api.POST('/stores/{id}/schedule-preview',{signal,headers:writeHeaders(s),params:{path:{id}},body});
        if(!r.response.ok)throw new ServiceError(r.response.status);
        const value=r.data;
        if(!value||typeof value.savedOpen!=='boolean'||typeof value.proposedOpen!=='boolean'||
          typeof value.revision!=='string'||!/^[1-9][0-9]*$/.test(value.revision)||Object.keys(value).length!==3)
          throw new ServiceError(503);
        return value;
      }),
    storeAvailability: (s: Session, id: number): Promise<StoreAvailability> =>
      bounded(async (signal) => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/availability", {
          signal,
          headers: headers(s),
          params: {
            path: { id },
          },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseStoreAvailability(r.data);
      }),
    setStoreAvailability: (
      s: Session,
      id: number,
      body: SetStoreAvailabilityInput,
    ): Promise<StoreAvailability> =>
      bounded(async (signal) => {
        if (!storeId(id) || !validStoreAvailabilityInput(body)) throw new ServiceError(400);
        const hasWeeklySettings =
          body.scheduleEnabled !== undefined || body.weeklyHours !== undefined;
        const hasClosureSettings = body.closedDates !== undefined;
        const hasServiceAreas = body.serviceAreaIds !== undefined;
        const hasStoreDelivery = body.storeDeliveryEnabled !== undefined;
        const hasPlatformDelivery = body.platformDeliveryEnabled !== undefined;
        const closedDates = body.closedDates
          ?.slice()
          .sort((left, right) => left.localeCompare(right, "en"));
        const serviceAreaIds = body.serviceAreaIds
          ?.slice()
          .sort((left, right) => left - right);
        const reason = body.pauseReason;
        const r = await api.PUT("/stores/{id}/availability", {
          signal,
          headers: writeHeaders(s),
          params: {
            path: { id },
          },
          body: {
            acceptingOrders: body.acceptingOrders,
            pauseReason: reason,
            pickupEnabled: body.pickupEnabled,
            deliveryEnabled: body.deliveryEnabled,
            revision: body.revision,
            ...(hasWeeklySettings
              ? {
                  scheduleEnabled: body.scheduleEnabled,
                  weeklyHours: body.weeklyHours,
                }
              : {}),
            ...(hasClosureSettings ? { closedDates } : {}),
            ...(hasServiceAreas ? { serviceAreaIds } : {}),
            ...(body.platformCityId !== undefined ? { platformCityId: body.platformCityId } : {}),
            ...(body.outsidePlatformHoursPolicy !== undefined
              ? { outsidePlatformHoursPolicy: body.outsidePlatformHoursPolicy }
              : {}),
            ...(hasStoreDelivery
              ? { storeDeliveryEnabled: body.storeDeliveryEnabled }
              : {}),
            ...(hasPlatformDelivery
              ? { platformDeliveryEnabled: body.platformDeliveryEnabled }
              : {}),
          },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (
          hasServiceAreas &&
          (!r.data || !Object.hasOwn(r.data, "serviceAreas"))
        )
          throw new ServiceError(503);
        if (
          (hasStoreDelivery || hasPlatformDelivery) &&
          (!r.data ||
            !Object.hasOwn(r.data, "storeDeliveryEnabled") ||
            !Object.hasOwn(r.data, "platformDeliveryEnabled"))
        )
          throw new ServiceError(503);
        const saved = parseStoreAvailability(r.data);
        if (
          saved.acceptingOrders !== body.acceptingOrders ||
          saved.pauseReason !== reason ||
          saved.pickupEnabled !== body.pickupEnabled ||
          saved.deliveryEnabled !== body.deliveryEnabled ||
          (body.platformCityId !== undefined && saved.platformCityId !== body.platformCityId) ||
          (body.outsidePlatformHoursPolicy !== undefined &&
            saved.outsidePlatformHoursPolicy !== body.outsidePlatformHoursPolicy) ||
          (hasStoreDelivery &&
            saved.storeDeliveryEnabled !== body.storeDeliveryEnabled) ||
          (hasPlatformDelivery &&
            saved.platformDeliveryEnabled !== body.platformDeliveryEnabled) ||
          (hasWeeklySettings &&
            (saved.scheduleEnabled !== body.scheduleEnabled ||
              !body.weeklyHours ||
              !sameWeeklyHours(saved.weeklyHours, body.weeklyHours))) ||
          (hasClosureSettings &&
            JSON.stringify(saved.closedDates) !==
              JSON.stringify(closedDates)) ||
          (hasServiceAreas &&
            JSON.stringify(
              saved.serviceAreas
                .map((area) => area.serviceAreaId)
                .sort((left, right) => left - right),
            ) !== JSON.stringify(serviceAreaIds)) ||
          saved.revision !== String(BigInt(body.revision) + BigInt(1))
        )
          throw new ServiceError(503);
        return saved;
      }),
    operatorPublishedStores: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET("/operator/published-stores", {
          signal,
          headers: headers(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const rows = parseStoreSubmissions(r.data);
        if (rows.some((row) => row.stage !== "published")) throw new ServiceError(503);
        return rows;
      }),
    storeSubmissions: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET("/operator/store-submissions", {
          signal,
          headers: headers(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseStoreSubmissions(r.data);
      }),
    decideStoreSubmission: (
      s: Session,
      id: number,
      body: StoreReviewDecision,
    ) =>
      bounded(async (signal) => {
        if (
          !storeId(id) ||
          (body.decision !== "publish" &&
            body.decision !== "return_to_draft") ||
          typeof body.revision !== "string" ||
          !/^[1-9][0-9]{0,18}$/.test(body.revision) ||
          typeof body.note !== "string" ||
          /^\p{White_Space}|\p{White_Space}$/u.test(body.note) ||
          Array.from(body.note).length > 240 ||
          !validDraftText(body.note) ||
          (body.decision === "return_to_draft" && body.note.trim().length === 0)
        )
          throw new ServiceError(400);
        const r = await api.POST("/operator/store-submissions/{id}/decision", {
          signal,
          headers: headers(s),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const saved = parseStoreSubmission(r.data);
        if (saved.id !== id || saved.revision === body.revision)
          throw new ServiceError(503);
        return saved;
      }),
  };
}
