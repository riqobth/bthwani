import {validQuantityOffer,validQuantityAllocations} from './quantity-validation';
import type { ClientContext } from "../../client-context";
import type {CouponValidationResult,CreateStoreCouponInput,OperatorStoreCoupon,SetStoreCouponStateInput,SetStoreCouponScheduleInput,StoreCoupon,ValidateStoreCouponInput} from './contracts';
import type {Session} from '../identity/contracts';
import { ServiceError } from "../../service-error";
import { storeId } from "../../validation/primitives";

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function validCouponBase(value: unknown): value is StoreCoupon {
  if (!isRecord(value)) return false;
  if (!storeId(value.id) || !storeId(value.storeId) || !storeId(value.revision)) return false;
  if (typeof value.code !== "string" || value.code.length < 3 || value.code.length > 32) return false;
  if (typeof value.title !== "string" || value.title.length < 1 || value.title.length > 80) return false;
  if (value.discountType !== "fixed_minor" && value.discountType !== "percent_bps" && value.discountType !== "buy_x_get_y") return false;
  if (typeof value.discountValue !== "number" || !Number.isSafeInteger(value.discountValue) || value.discountValue <= 0) return false;
  if (value.discountType !== "fixed_minor" && value.discountValue > 10000) return false;
  if (value.discountType === "buy_x_get_y" && !validQuantityOffer(value.quantityOffer)) return false;
  if (value.discountType !== "buy_x_get_y" && value.quantityOffer !== undefined) return false;
  if (value.discountType === "fixed_minor" && (typeof value.currency !== "string" || !/^[A-Z]{3}$/.test(value.currency))) return false;
  if (typeof value.minSubtotalMinor !== "number" || !Number.isSafeInteger(value.minSubtotalMinor) || value.minSubtotalMinor < 0) return false;
  if (typeof value.redeemedCount !== "number" || !Number.isSafeInteger(value.redeemedCount) || value.redeemedCount < 0) return false;
  if (value.maxRedemptions !== undefined && value.maxRedemptions !== null && (typeof value.maxRedemptions !== "number" || !Number.isSafeInteger(value.maxRedemptions) || value.maxRedemptions <= 0)) return false;
  if ((value.fundingSource !== "merchant" && value.fundingSource !== "platform")) return false;
  if (typeof value.active !== "boolean" || typeof value.firstOrderOnly !== "boolean" || typeof value.customerBound !== "boolean") return false;
  for (const instant of [value.startsAt, value.expiresAt]) {
    if (instant !== undefined && instant !== null &&
        (typeof instant !== "string" || !Number.isFinite(Date.parse(instant)))) return false;
  }
  return typeof value.createdAt === "string" && typeof value.updatedAt === "string";
}

function parseCoupon(value: unknown): StoreCoupon {
  if (!validCouponBase(value)) throw new ServiceError(503);
  return value;
}

function parseOperatorCoupon(value: unknown): OperatorStoreCoupon {
  if (!validCouponBase(value)) throw new ServiceError(503);
  const rec = value as unknown as Record<string, unknown>;
  if (typeof rec.storeName !== "string" || rec.storeName.length < 1 || rec.storeName.length > 160) {
    throw new ServiceError(503);
  }
  return value as OperatorStoreCoupon;
}

function parseValidation(value: unknown): CouponValidationResult {
  if (!isRecord(value) || typeof value.valid !== "boolean" ||
      (value.firstOrderOnly !== undefined && typeof value.firstOrderOnly !== "boolean") ||
      (value.customerBound !== undefined && typeof value.customerBound !== "boolean")) throw new ServiceError(503);
  if (typeof value.discountMinor !== "number" || !Number.isSafeInteger(value.discountMinor) || value.discountMinor < 0) {
    throw new ServiceError(503);
  }
  if (typeof value.finalSubtotalMinor !== "number" || !Number.isSafeInteger(value.finalSubtotalMinor) || value.finalSubtotalMinor < 0) {
    throw new ServiceError(503);
  }
  if(value.quantityFingerprint!==undefined||value.quantityAllocations!==undefined||value.quantityOffer!==undefined){
    if(typeof value.quantityFingerprint!=='string'||!/^[a-f0-9]{64}$/.test(value.quantityFingerprint)||
      !validQuantityOffer(value.quantityOffer)||!validQuantityAllocations(value.quantityAllocations)||
      value.quantityAllocations.reduce((sum,a)=>sum+BigInt(a.discountMinor),0n)!==BigInt(value.discountMinor))throw new ServiceError(503);
  }
  return value as unknown as CouponValidationResult;
}

export function promotionsOperations(context: ClientContext) {
  const { api, headers, bounded } = context;
  return {
    issueStoreCouponRecipient: (s: Session, id: number) =>
      bounded(async (signal): Promise<{code:string;expiresAt:string}> => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.POST("/me/stores/{id}/coupon-recipient", {
          signal, headers: context.writeHeaders(s), params: {path:{id}},
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!r.data || !/^[a-f0-9]{64}$/.test(r.data.code) || !Number.isFinite(Date.parse(r.data.expiresAt)))
          throw new ServiceError(503);
        return r.data;
      }),
    revokeStoreCouponRecipient: (s: Session, id: number) =>
      bounded(async (signal): Promise<void> => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.DELETE("/me/stores/{id}/coupon-recipient", {
          signal, headers: context.writeHeaders(s), params: {path:{id}},
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
      }),
    storeCoupons: (s: Session, id: number) =>
      bounded(async (signal): Promise<StoreCoupon[]> => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/coupons", {
          signal,
          headers: headers(s),
          params: { path: { id } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseCoupon);
      }),
    createStoreCoupon: (s: Session, id: number, body: CreateStoreCouponInput) =>
      bounded(async (signal): Promise<StoreCoupon> => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.POST("/stores/{id}/coupons", {
          signal,
          headers: headers(s),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseCoupon(r.data);
      }),
    setStoreCouponSchedule: (s: Session, id: number, couponId: number, body: SetStoreCouponScheduleInput) =>
      bounded(async (signal): Promise<StoreCoupon> => {
        const instant = (v: unknown) => v === null || typeof v === "string" && Number.isFinite(Date.parse(v));
        if (!storeId(id) || !storeId(couponId) || !storeId(body.revision) ||
          !instant(body.startsAt) || !instant(body.expiresAt) ||
          body.startsAt && body.expiresAt && Date.parse(body.expiresAt) <= Date.parse(body.startsAt))
          throw new ServiceError(400);
        const r = await api.POST("/stores/{id}/coupons/{couponId}/schedule", {
          signal, headers: headers(s), params: { path: { id, couponId } }, body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const out = parseCoupon(r.data);
        const time = (v: string | null | undefined) => v ? Date.parse(v) : null;
        if (out.id !== couponId || out.storeId !== id || out.revision !== body.revision + 1 ||
          time(out.startsAt) !== time(body.startsAt) || time(out.expiresAt) !== time(body.expiresAt))
          throw new ServiceError(503);
        return out;
      }),
    setStoreCouponState: (s: Session, id: number, couponId: number, body: SetStoreCouponStateInput) =>
      bounded(async (signal): Promise<StoreCoupon> => {
        if (!storeId(id) || !storeId(couponId) || !storeId(body.revision)) throw new ServiceError(400);
        const r = await api.POST("/stores/{id}/coupons/{couponId}/state", {
          signal,
          headers: headers(s),
          params: { path: { id, couponId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseCoupon(r.data);
      }),
    previewStoreCoupon: (s: Session, id: number, coupon: CreateStoreCouponInput, subtotalMinor: number, currency: string) =>
      bounded(async (signal): Promise<CouponValidationResult> => {
        if (!storeId(id) || !Number.isSafeInteger(subtotalMinor) || subtotalMinor < 1 || !/^[A-Z]{3}$/.test(currency)) throw new ServiceError(400);
        const r = await api.POST("/stores/{id}/coupons/preview", {
          signal, headers: context.writeHeaders(s), params: { path: { id } }, body: { coupon, subtotalMinor, currency },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseValidation(r.data);
      }),
    validateStoreCoupon: (id: number, body: ValidateStoreCouponInput, session?:Session) =>
      bounded(async (signal): Promise<CouponValidationResult> => {
        if (!storeId(id)) throw new ServiceError(400);
        const options={signal,params:{path:{id}},body};
        const r=session?await api.POST("/me/stores/{id}/coupons/validate",{...options,headers:headers(session)}):
          await api.POST("/public/stores/{id}/coupons/validate",options);
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseValidation(r.data);
      }),
    operatorCoupons: (s: Session) =>
      bounded(async (signal): Promise<OperatorStoreCoupon[]> => {
        const r = await api.GET("/operator/promotions/coupons", {
          signal,
          headers: headers(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseOperatorCoupon);
      }),
  };
}
