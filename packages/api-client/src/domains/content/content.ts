import type { ClientContext } from "../../client-context";
import type {CreateMerchandisingBannerInput,MerchandisingBanner,UpdateMerchandisingBannerInput} from './contracts';
import type {Session} from '../identity/contracts';
import { ServiceError } from "../../service-error";
import { validCatalogBase64 } from "../catalog/catalog-images";
import { storeId } from "../../validation/primitives";
import { reelOperations } from "./reels";

const digestPattern=/^[0-9a-f]{64}$/;
const requestIdPattern=/^(?!00000000-0000-0000-0000-000000000000$)[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const tones = new Set(["accent", "highlight", "success", "info"]);
const statuses = new Set(["draft", "published", "archived"]);
const placements = new Set(["discovery", "discovery_offers", "reservations"]);

function validDestination(placement: string, value: unknown): boolean {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const d = value as Record<string, unknown>;
  if (placement === "discovery" && ["none", "browse", "parcels", "rides", "market", "reservations"].includes(String(d.kind))) {
    return Object.keys(d).length === 1;
  }
  if ((placement === "discovery" || placement === "discovery_offers") && d.kind === "store") {
    return Object.keys(d).length === 2 && storeId(d.storeId);
  }
  if (placement === "reservations" && d.kind === "none") return Object.keys(d).length === 1;
  return placement === "reservations" && d.kind === "reservation_offer" && Object.keys(d).length === 3 &&
    storeId(d.storeId) && storeId(d.offerId);
}

function parseBanner(value: unknown): MerchandisingBanner {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    throw new ServiceError(503);
  }
  const r = value as Record<string, unknown>;
  if (
    !storeId(r.id) ||
    !storeId(r.revision) ||
    typeof r.title !== "string" ||
    r.title.trim().length < 1 ||
    typeof r.subtitle !== "string" ||
    typeof r.ctaLabel !== "string" ||
    typeof r.placement !== "string" ||
    !placements.has(r.placement) ||
    !validDestination(r.placement, r.destination) ||
    typeof r.tone !== "string" ||
    !tones.has(r.tone) ||
    typeof r.status !== "string" ||
    !statuses.has(r.status) ||
    typeof r.sortOrder !== "number" ||
    !Number.isInteger(r.sortOrder) ||
    r.sortOrder < 0 ||
    r.sortOrder > 10000 ||
    (r.image!==undefined && r.image!==null && (typeof r.image!=="object" ||
      !digestPattern.test((r.image as Record<string,unknown>).digest as string) ||
      typeof (r.image as Record<string,unknown>).alt!=="string" || !(r.image as {alt:string}).alt.trim())) ||
    (r.startsAt!==undefined && r.startsAt!==null && (typeof r.startsAt!=="string" || !Number.isFinite(Date.parse(r.startsAt)))) ||
    (r.endsAt!==undefined && r.endsAt!==null && (typeof r.endsAt!=="string" || !Number.isFinite(Date.parse(r.endsAt)))) ||
    typeof r.createdAt !== "string" ||
    typeof r.updatedAt !== "string"
  ) {
    throw new ServiceError(503);
  }
  return value as MerchandisingBanner;
}

function validBannerInput(
  body: CreateMerchandisingBannerInput | UpdateMerchandisingBannerInput,
): boolean {
  return (
    body.title.trim().length >= 1 &&
    body.title.trim().length <= 120 &&
    placements.has(body.placement) &&
    validDestination(body.placement, body.destination) &&
    (!('requestId' in body)||requestIdPattern.test(body.requestId)) &&
    tones.has(body.tone) &&
    statuses.has(body.status) &&
    Number.isInteger(body.sortOrder) &&
    body.sortOrder >= 0 &&
    body.sortOrder <= 10000
  );
}

export function contentOperations(context: ClientContext) {
  const { api, apiUrl, headers, writeHeaders, bounded } = context;
  return {
    ...reelOperations(context),
    publicBannerPage:(placement:MerchandisingBanner['placement'],before?:number)=>bounded(async signal=>{
      if(before!==undefined&&!storeId(before))throw new ServiceError(400);
      const r=await api.GET("/content/banners/page",{signal,params:{query:{placement,before}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const page=r.data;
      if(!page||!Array.isArray(page.items)||page.items.length>24||(page.nextBefore!==null&&!storeId(page.nextBefore)))throw new ServiceError(503);
      const items=page.items.map(parseBanner);
      if(items.some((item,i)=>{const prev=items[i-1];return !item.image||(prev!==undefined&&item.id>=prev.id)||(before!==undefined&&item.id>=before);})||
        (page.nextBefore!==null&&(items.length!==24||items.at(-1)?.id!==page.nextBefore)))throw new ServiceError(503);
      return {items,nextBefore:page.nextBefore};
    }),
    publicBannerImageUri:(id:number,digest:string,placement:MerchandisingBanner['placement'])=>{
      if(!storeId(id)||!digestPattern.test(digest)||!placements.has(placement))throw new ServiceError(400);
      return `${apiUrl}/content/banners/${id}/images/${digest}?placement=${placement}`;
    },
    operatorBannerImage:(session:Session,id:number)=>bounded(async signal=>{
      if(!storeId(id))throw new ServiceError(400);
      const r=await api.GET("/operator/content/banners/{id}/image",{signal,headers:headers(session),params:{path:{id}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const image=r.data;
      if(!image||typeof image.alt!=="string"||typeof image.rightsReference!=="string"||
        (image.digest===""?image.base64!==""||image.alt!==""||image.rightsReference!=="":
          !digestPattern.test(image.digest)||!validCatalogBase64(image.base64)||!image.alt||!image.rightsReference))throw new ServiceError(503);
      return image;
    }),
    setOperatorBannerImage:(session:Session,id:number,body:{revision:number;alt:string;rightsReference:string;base64:string;rightsConfirmed:boolean})=>bounded(async signal=>{
      if(!storeId(id)||!storeId(body.revision)||(body.base64!==""&&(!validCatalogBase64(body.base64)||
        !body.alt.trim()||!body.rightsReference.trim()||!body.rightsConfirmed))||
        (body.base64===""&&(body.alt!==""||body.rightsReference!=="")))throw new ServiceError(400);
      const r=await api.PUT("/operator/content/banners/{id}/image",{signal,headers:writeHeaders(session),params:{path:{id}},body});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const banner=parseBanner(r.data);
      if(banner.id!==id)throw new ServiceError(503);
      return banner;
    }),
    publishedBanners: (placement:MerchandisingBanner['placement']) =>
      bounded(async (signal): Promise<MerchandisingBanner[]> => {
        const r = await api.GET("/content/banners", { signal, params:{query:{placement}} });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseBanner);
      }),
    operatorBanners: (s: Session) =>
      bounded(async (signal): Promise<MerchandisingBanner[]> => {
        const r = await api.GET("/operator/content/banners", {
          signal,
          headers: headers(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseBanner);
      }),
    moveOperatorBanner: (s: Session, id: number, body: {revision:number;neighborId:number;neighborRevision:number;direction:'up'|'down'}) =>
      bounded(async (signal): Promise<MerchandisingBanner[]> => {
        if (!storeId(id) || !storeId(body.revision) || !storeId(body.neighborId) ||
            !storeId(body.neighborRevision) || id===body.neighborId ||
            (body.direction!=='up' && body.direction!=='down')) throw new ServiceError(400);
        const r=await api.POST("/operator/content/banners/{id}/move", {
          signal, headers:headers(s), params:{path:{id}}, body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseBanner);
      }),
    scheduleOperatorBanner: (s: Session, id: number, body: {revision:number;startsAt:string|null;endsAt:string|null}) =>
      bounded(async (signal): Promise<MerchandisingBanner> => {
        const validTime=(value:string|null)=>value===null || (typeof value==="string" && Number.isFinite(Date.parse(value)));
        if (!storeId(id) || !storeId(body.revision) || !validTime(body.startsAt) || !validTime(body.endsAt) ||
            (body.startsAt!==null && body.endsAt!==null && Date.parse(body.startsAt)>=Date.parse(body.endsAt))) throw new ServiceError(400);
        const r=await api.PATCH("/operator/content/banners/{id}/schedule", {
          signal, headers:headers(s), params:{path:{id}}, body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const receipt=parseBanner(r.data);
        if(receipt.id!==id) throw new ServiceError(503);
        return receipt;
      }),
    createOperatorBanner: (s: Session, body: CreateMerchandisingBannerInput) =>
      bounded(async (signal): Promise<MerchandisingBanner> => {
        if (!validBannerInput(body)) throw new ServiceError(400);
        const r = await api.POST("/operator/content/banners", {
          signal,
          headers: headers(s),
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseBanner(r.data);
      }),
    updateOperatorBanner: (
      s: Session,
      id: number,
      body: UpdateMerchandisingBannerInput,
    ) =>
      bounded(async (signal): Promise<MerchandisingBanner> => {
        if (!storeId(id) || !storeId(body.revision) || !validBannerInput(body)) {
          throw new ServiceError(400);
        }
        const r = await api.PATCH("/operator/content/banners/{id}", {
          signal,
          headers: headers(s),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const receipt = parseBanner(r.data);
        if (receipt.id !== id) throw new ServiceError(503);
        return receipt;
      }),
  };
}
