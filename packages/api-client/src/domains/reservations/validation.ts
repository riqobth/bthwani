import type {
  CustomerReservation, CustomerReservationPage, MerchantReservation, MerchantReservationOffer,
  MerchantReservationWorkspace, ReservationAvailability, ReservationOffer, ReservationOfferDetail,
} from './contracts';
import { ServiceError } from '../../service-error';
import { isIsoDate, isNonNilUuid, isTimestamp, nonnegativeMinor, record, storeId, validCurrencyCode } from '../../validation/primitives';

const revision = (value: unknown): value is string => typeof value === 'string' && /^[1-9][0-9]{0,18}$/.test(value) && BigInt(value) <= 9223372036854775807n;
const mode = (value: unknown): value is 'date_range' | 'appointment' => value === 'date_range' || value === 'appointment';
const priceUnit = (value: unknown): value is 'day' | 'hour' | 'booking' => value === 'day' || value === 'hour' || value === 'booking';
const state = (value: unknown): value is CustomerReservation['state'] => value === 'requested' || value === 'confirmed' || value === 'declined' || value === 'cancelled';
const capacity = (value: unknown): value is number => Number.isSafeInteger(value) && Number(value) >= 1 && Number(value) <= 1_000_000;
const text = (value: unknown, max: number, required = true): value is string => typeof value === 'string' && (!required || value.trim().length > 0) && value.trim() === value && Array.from(value).length <= max && !/[\p{Cc}\uFFFD]/u.test(value);
const validDuration = (value: unknown): value is number | null => value === null || Number.isSafeInteger(value) && Number(value) >= 1 && Number(value) <= 1440;
const validPhone = (value: unknown): value is string => typeof value === 'string' && /^\+[1-9][0-9]{7,14}$/.test(value);
const validZone = (value: unknown): value is string => {
  if (typeof value !== 'string' || !value || value.length > 100) return false;
  try { new Intl.DateTimeFormat('en', { timeZone: value }); return true; } catch { return false; }
};
function fail(): never { throw new ServiceError(503); }

export function parseReservationOffer(value: unknown): ReservationOffer {
  if (!record(value) || !storeId(value.id) || !storeId(value.storeId) || !storeId(value.categoryId) ||
      !text(value.storeName, 200) || !text(value.categoryName, 200) || !text(value.title, 120) || !text(value.summary, 400, false) ||
      !mode(value.mode) || !validDuration(value.appointmentDurationMinutes) || !priceUnit(value.priceUnit) ||
      !nonnegativeMinor(value.unitPriceMinor) || !validCurrencyCode(value.currency) || !revision(value.revision) ||
      !text(value.city, 100) || !capacity(value.capacity) ||
      (value.mode === 'date_range' && (value.appointmentDurationMinutes !== null || value.priceUnit !== 'day')) ||
      (value.mode === 'appointment' && (value.appointmentDurationMinutes === null || value.priceUnit === 'day' ||
        value.priceUnit === 'hour' && value.appointmentDurationMinutes % 60 !== 0))) return fail();
  return value as unknown as ReservationOffer;
}

export function parseReservationOfferDetail(value: unknown): ReservationOfferDetail {
  const card = parseReservationOffer(value);
  if (!record(value) || !text(value.description, 5000, false) || !text(value.terms, 5000)) return fail();
  const amenities = Array.isArray(value.amenities)
    ? value.amenities.filter((item): item is string => typeof item === 'string' && item.trim().length > 0 && item.length <= 80)
    : undefined;
  const bookingDepositMinor = typeof value.bookingDepositMinor === 'number' && Number.isSafeInteger(value.bookingDepositMinor) && value.bookingDepositMinor >= 0
    ? value.bookingDepositMinor : null;
  const securityDepositMinor = typeof value.securityDepositMinor === 'number' && Number.isSafeInteger(value.securityDepositMinor) && value.securityDepositMinor >= 0
    ? value.securityDepositMinor : null;
  const securityDepositNote = typeof value.securityDepositNote === 'string' ? value.securityDepositNote.trim() : '';
  const weekendSurchargeMinor = typeof value.weekendSurchargeMinor === 'number' && Number.isSafeInteger(value.weekendSurchargeMinor) && value.weekendSurchargeMinor >= 0
    ? value.weekendSurchargeMinor : null;
  const packages = Array.isArray(value.packages)
    ? value.packages.filter((p): p is Record<string, unknown> => record(p) && typeof p.id === 'number' && typeof p.title === 'string' && nonnegativeMinor(p.priceMinor))
        .map((p) => ({
          id: p.id as number,
          title: p.title as string,
          timeWindow: typeof p.timeWindow === 'string' ? p.timeWindow : '',
          durationLabel: typeof p.durationLabel === 'string' ? p.durationLabel : '',
          priceMinor: p.priceMinor as number,
          originalPriceMinor: typeof p.originalPriceMinor === 'number' && nonnegativeMinor(p.originalPriceMinor) ? p.originalPriceMinor : null,
          discountPercent: typeof p.discountPercent === 'number' && Number.isInteger(p.discountPercent) ? p.discountPercent : null,
          maxGuests: typeof p.maxGuests === 'number' && Number.isInteger(p.maxGuests) ? p.maxGuests : null,
          loyaltyPoints: typeof p.loyaltyPoints === 'number' && Number.isFinite(p.loyaltyPoints) && p.loyaltyPoints >= 0 ? p.loyaltyPoints : null,
        }))
    : undefined;
  const coverImageUrl = typeof value.coverImageUrl === 'string' && value.coverImageUrl.length > 0 ? value.coverImageUrl : null;
  const roomsSummary = typeof value.roomsSummary === 'string' ? value.roomsSummary.trim() : '';
  const extraGuestFeeMinor = typeof value.extraGuestFeeMinor === 'number' && Number.isSafeInteger(value.extraGuestFeeMinor) && value.extraGuestFeeMinor >= 0
    ? value.extraGuestFeeMinor : null;
  const lateCheckoutFeeMinor = typeof value.lateCheckoutFeeMinor === 'number' && Number.isSafeInteger(value.lateCheckoutFeeMinor) && value.lateCheckoutFeeMinor >= 0
    ? value.lateCheckoutFeeMinor : null;
  const childrenPolicy = typeof value.childrenPolicy === 'string' ? value.childrenPolicy.trim() : '';
  const locationLat = typeof value.locationLat === 'number' && Number.isFinite(value.locationLat) && value.locationLat >= -90 && value.locationLat <= 90
    ? value.locationLat : null;
  const locationLng = typeof value.locationLng === 'number' && Number.isFinite(value.locationLng) && value.locationLng >= -180 && value.locationLng <= 180
    ? value.locationLng : null;
  return {
    ...card,
    description: value.description,
    terms: value.terms,
    coverImageUrl,
    roomsSummary,
    extraGuestFeeMinor,
    lateCheckoutFeeMinor,
    childrenPolicy,
    locationLat,
    locationLng,
    ...(amenities ? { amenities } : {}),
    bookingDepositMinor,
    securityDepositMinor,
    securityDepositNote,
    weekendSurchargeMinor,
    ...(packages ? { packages } : {}),
  } as ReservationOfferDetail;
}

export function parseReservationAvailability(value: unknown): ReservationAvailability {
  if (!record(value) || typeof value.available !== 'boolean' || !Number.isSafeInteger(value.remaining) || Number(value.remaining) < 0 ||
      !capacity(value.capacity) || !isTimestamp(value.startsAtUtc) || !isTimestamp(value.endsAtUtc) || Date.parse(value.endsAtUtc) <= Date.parse(value.startsAtUtc) ||
      !validZone(value.storeTimeZone) || !revision(value.availabilityRevision)) return fail();
  return value as unknown as ReservationAvailability;
}

function validReservation(value: unknown, merchant: boolean): value is CustomerReservation | MerchantReservation {
  if (!record(value) || !storeId(value.id) || !storeId(value.storeId) || !storeId(value.offerId) || !revision(value.offerRevision) ||
      !storeId(value.categoryId) || !mode(value.mode) || !isTimestamp(value.startsAtUtc) || !isTimestamp(value.endsAtUtc) ||
      Date.parse(value.endsAtUtc) <= Date.parse(value.startsAtUtc) || !validZone(value.storeTimeZone) || !capacity(value.quantity) ||
      !priceUnit(value.priceUnit) || !nonnegativeMinor(value.unitPriceMinor) || !nonnegativeMinor(value.totalMinor) ||
      !validCurrencyCode(value.currency) || !text(value.acceptedTerms, 5000) || !state(value.state) || !revision(value.revision) ||
      !isTimestamp(value.createdAt)) return false;
  if (!merchant && (!text(value.storeName, 200) || !text(value.offerTitle, 120))) return false;
  if (merchant) return (value.contactName === null || text(value.contactName, 100)) &&
    (value.contactPhone === null || validPhone(value.contactPhone));
  return text(value.contactName, 100) && validPhone(value.contactPhone);
}

export function parseCustomerReservation(value: unknown): CustomerReservation {
  if (!validReservation(value, false)) return fail();
  return value as CustomerReservation;
}

export function parseCustomerReservationPage(value: unknown): CustomerReservationPage {
  if (!record(value) || !Array.isArray(value.items) || value.items.length > 100 || !Number.isSafeInteger(value.nextAfter) || Number(value.nextAfter) < 0) return fail();
  const items = value.items.map(parseCustomerReservation);
  const seen = new Set<number>();
  for (const item of items) {
    if (seen.has(item.id)) return fail();
    seen.add(item.id);
  }
  return { items, nextAfter: Number(value.nextAfter) };
}

export function parseMerchantReservationOffer(value: unknown): MerchantReservationOffer {
  if (!record(value) || !storeId(value.id) || !storeId(value.storeId) || !storeId(value.categoryId) ||
      !text(value.title, 120) || !text(value.description, 5000, false) || !text(value.terms, 5000) ||
      !mode(value.mode) || !validDuration(value.appointmentDurationMinutes) || !priceUnit(value.priceUnit) ||
      !nonnegativeMinor(value.unitPriceMinor) || !validCurrencyCode(value.currency) ||
      !(value.state === 'draft' || value.state === 'published' || value.state === 'paused') || !revision(value.revision) ||
      !capacity(value.capacity) || !revision(value.availabilityRevision)) return fail();
  return value as unknown as MerchantReservationOffer;
}

function parseMerchantReservation(value: unknown): MerchantReservation {
  if (!record(value) || !storeId(value.id) || !storeId(value.storeId) || !storeId(value.offerId) || !revision(value.offerRevision) ||
      !storeId(value.categoryId) || !mode(value.mode) || !isTimestamp(value.startsAtUtc) || !isTimestamp(value.endsAtUtc) ||
      Date.parse(value.endsAtUtc) <= Date.parse(value.startsAtUtc) || !validZone(value.storeTimeZone) || !capacity(value.quantity) ||
      !priceUnit(value.priceUnit) || !nonnegativeMinor(value.unitPriceMinor) || !nonnegativeMinor(value.totalMinor) ||
      !validCurrencyCode(value.currency) || !text(value.acceptedTerms, 5000) || !state(value.state) || !revision(value.revision) ||
      !isTimestamp(value.createdAt) || value.contactName !== null && !text(value.contactName, 100) ||
      value.contactPhone !== null && !validPhone(value.contactPhone)) return fail();
  return value as MerchantReservation;
}

export function parseMerchantReservationWorkspace(value: unknown, store: number): MerchantReservationWorkspace {
  if (!record(value) || value.storeId !== store || typeof value.eligible !== 'boolean' || typeof value.shoppingEnabled !== 'boolean' ||
      value.categoryId !== null && !storeId(value.categoryId) ||
      value.storeTimeZone !== null && !validZone(value.storeTimeZone) || value.eligible && (value.categoryId === null || value.storeTimeZone === null) ||
      !Array.isArray(value.offers) ||
      !Array.isArray(value.blocks) || !Array.isArray(value.reservations) || !Number.isSafeInteger(value.nextAfter) || Number(value.nextAfter) < 0) return fail();
  const offers = value.offers.map(parseMerchantReservationOffer);
  const reservations = value.reservations.map(parseMerchantReservation);
  const blocks = value.blocks.map(block => {
    if (!record(block) || !storeId(block.id) || !storeId(block.offerId) || !isTimestamp(block.startsAtUtc) || !isTimestamp(block.endsAtUtc) ||
        Date.parse(block.endsAtUtc) <= Date.parse(block.startsAtUtc) || !capacity(block.quantity) || typeof block.active !== 'boolean' ||
        !revision(block.revision) || !revision(block.availabilityRevision)) return fail();
    return block;
  });
  return { storeId: store, eligible: value.eligible, shoppingEnabled: value.shoppingEnabled, categoryId: value.categoryId as number | null, storeTimeZone: value.storeTimeZone as string | null, offers, blocks, reservations, nextAfter: Number(value.nextAfter) } as MerchantReservationWorkspace;
}

export const reservationInputRules = {
  uuid: isNonNilUuid,
  date: isIsoDate,
  mode,
  priceUnit,
  revision,
  capacity,
  text,
  validDuration,
  phone: validPhone,
  currency: validCurrencyCode,
};
