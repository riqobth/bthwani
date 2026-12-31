import type { ClientContext } from '../../client-context';
import type { Session } from '../identity/contracts';
import type {
  CancelReservationInput, CreateReservationBlockInput, CreateReservationInput, CreateReservationOfferInput,
  MerchantReservationWorkspace, RemoveReservationBlockInput, ReservationNotification, ReservationNotificationPage,
  ReservationTransitionInput, UpdateReservationOfferInput,
} from './contracts';
import { ServiceError } from '../../service-error';
import { isNonNilUuid, storeId, validCurrencyCode } from '../../validation/primitives';
import { parseCustomerReservation, parseCustomerReservationPage, parseMerchantReservationWorkspace,
  parseMerchantReservationOffer, parseReservationAvailability, parseReservationOffer, parseReservationOfferDetail,
  reservationInputRules } from './validation';

export type ReservationOfferFilters = {
  after?: number;
  categoryId?: number;
  city?: string;
  mode?: 'date_range' | 'appointment';
  currency?: string;
  query?: string;
};
export type ReservationAvailabilityQuery = {
  mode: 'date_range' | 'appointment';
  quantity: number;
  startDate?: string;
  endDate?: string;
  startLocal?: string;
};

function validReservationInput(body: CreateReservationInput): boolean {
  if (!isNonNilUuid(body.requestId) || !storeId(body.offerId) || !reservationInputRules.revision(body.expectedOfferRevision) ||
      !reservationInputRules.mode(body.mode) || !reservationInputRules.capacity(body.quantity) ||
      !reservationInputRules.text(body.contactName, 100) || !reservationInputRules.phone(body.phone) ||
      body.contactConsentVersion !== 'reservation-contact-v1') return false;
  if (body.mode === 'date_range') return reservationInputRules.date(body.startDate) && reservationInputRules.date(body.endDate) &&
    body.startLocal === null && body.endDate > body.startDate && Date.parse(`${body.endDate}T00:00:00Z`) - Date.parse(`${body.startDate}T00:00:00Z`) <= 365 * 86400000;
  return body.startDate === null && body.endDate === null && typeof body.startLocal === 'string' &&
    /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(body.startLocal) &&
    Number.isFinite(Date.parse(`${body.startLocal}:00Z`)) && new Date(`${body.startLocal}:00Z`).toISOString().startsWith(body.startLocal);
}

function validOfferInput(body: CreateReservationOfferInput | UpdateReservationOfferInput): boolean {
  const withRevision = 'expectedRevision' in body;
  return isNonNilUuid(body.requestId) && (!withRevision || reservationInputRules.revision(body.expectedRevision)) &&
    reservationInputRules.text(body.title, 120) && reservationInputRules.text(body.description, 5000, false) &&
    reservationInputRules.text(body.terms, 5000) && storeId(body.categoryId) && reservationInputRules.mode(body.mode) &&
    reservationInputRules.priceUnit(body.priceUnit) && Number.isSafeInteger(body.unitPriceMinor) && body.unitPriceMinor >= 0 &&
    validCurrencyCode(body.currency) && reservationInputRules.capacity(body.capacity) &&
    (body.state === 'draft' || body.state === 'published' || body.state === 'paused') &&
    (body.mode === 'date_range' ? body.appointmentDurationMinutes === null && body.priceUnit === 'day' :
      typeof body.appointmentDurationMinutes === 'number' && Number.isSafeInteger(body.appointmentDurationMinutes) &&
      body.appointmentDurationMinutes >= 1 && body.appointmentDurationMinutes <= 1440 && body.priceUnit !== 'day' &&
      (body.priceUnit !== 'hour' || body.appointmentDurationMinutes % 60 === 0));
}

function validBlockTimes(body: CreateReservationBlockInput): boolean {
  return /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/.test(body.startsAtUtc) &&
    /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/.test(body.endsAtUtc) &&
    Number.isFinite(Date.parse(body.startsAtUtc)) && Number.isFinite(Date.parse(body.endsAtUtc)) &&
    Date.parse(body.endsAtUtc) > Date.parse(body.startsAtUtc) && reservationInputRules.capacity(body.quantity) &&
    isNonNilUuid(body.requestId) && reservationInputRules.revision(body.expectedAvailabilityRevision);
}

const notificationKinds = new Set(['requested', 'confirmed', 'declined', 'cancelled']);
function parseReservationNotification(value: unknown): ReservationNotification {
  if (!value || typeof value !== 'object') throw new ServiceError(503);
  const item = value as Record<string, unknown>;
  if (!storeId(item.id) || !storeId(item.reservationId) || !storeId(item.storeId) || !storeId(item.offerId) ||
      typeof item.offerTitle !== 'string' || !item.offerTitle || typeof item.storeName !== 'string' || !item.storeName ||
      typeof item.kind !== 'string' || !notificationKinds.has(item.kind) ||
      typeof item.createdAt !== 'string' || !Number.isFinite(Date.parse(item.createdAt)) ||
      typeof item.read !== 'boolean') throw new ServiceError(503);
  return item as unknown as ReservationNotification;
}
function parseReservationNotificationPage(value: unknown, before?: number): ReservationNotificationPage {
  if (!value || typeof value !== 'object') throw new ServiceError(503);
  const page = value as Record<string, unknown>;
  if (!Array.isArray(page.items) || page.items.length > 20 || typeof page.more !== 'boolean' || (page.more && page.items.length !== 20)) throw new ServiceError(503);
  const items = page.items.map(parseReservationNotification);
  for (let i = 0; i < items.length; i++) {
    const current = items[i];
    if (!current || (before !== undefined && current.id >= before)) throw new ServiceError(503);
    const prev = items[i - 1];
    if (i > 0 && (!prev || current.id >= prev.id)) throw new ServiceError(503);
  }
  return { items, more: page.more };
}

export function reservationOperations(context: ClientContext) {
  const { api, headers, writeHeaders, bounded } = context;
  return {
    publicReservationOffers: (filters: ReservationOfferFilters = {}) => bounded(async signal => {
      const after = filters.after ?? 0;
      if (!Number.isSafeInteger(after) || after < 0 || filters.categoryId !== undefined && !storeId(filters.categoryId) ||
          filters.city !== undefined && (!reservationInputRules.text(filters.city, 100) || !filters.city) ||
          filters.mode !== undefined && !reservationInputRules.mode(filters.mode) ||
          filters.currency !== undefined && !validCurrencyCode(filters.currency) ||
          filters.query !== undefined && (!reservationInputRules.text(filters.query, 100) || !filters.query)) throw new ServiceError(400);
      const r = await api.GET('/reservations/offers', { signal, cache: 'no-store', params: { query: filters } });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      if (!r.data || !Array.isArray(r.data.items) || r.data.items.length > 24 || !Number.isSafeInteger(r.data.nextAfter) || r.data.nextAfter < 0) throw new ServiceError(503);
      const items = r.data.items.map(parseReservationOffer);
      let lastId = after;
      for (const item of items) {
        if (item.id <= lastId) throw new ServiceError(503);
        lastId = item.id;
      }
      if (r.data.nextAfter !== 0 && (!items.length || r.data.nextAfter !== lastId)) throw new ServiceError(503);
      return { items, nextAfter: r.data.nextAfter };
    }),
    publicReservationOffer: (id: number) => bounded(async signal => {
      if (!storeId(id)) throw new ServiceError(400);
      const r = await api.GET('/reservations/offers/{id}', { signal, cache: 'no-store', params: { path: { id } } });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      const detail = parseReservationOfferDetail(r.data);
      if (detail.id !== id) throw new ServiceError(503);
      return detail;
    }),
    publicReservationAvailability: (id: number, query: ReservationAvailabilityQuery) => bounded(async signal => {
      if (!storeId(id) || !reservationInputRules.mode(query.mode) || !reservationInputRules.capacity(query.quantity) ||
          (query.mode === 'date_range' ? !reservationInputRules.date(query.startDate) || !reservationInputRules.date(query.endDate) || query.startLocal !== undefined :
            typeof query.startLocal !== 'string' || !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(query.startLocal) || query.startDate !== undefined || query.endDate !== undefined)) throw new ServiceError(400);
      const r = await api.GET('/reservations/offers/{id}/availability', { signal, cache: 'no-store', params: { path: { id }, query } });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      const result = parseReservationAvailability(r.data);
      if (result.availabilityRevision === '') throw new ServiceError(503);
      return result;
    }),
    customerReservations: (s: Session, after = 0) => bounded(async signal => {
      if (!Number.isSafeInteger(after) || after < 0) throw new ServiceError(400);
      const r = await api.GET('/me/reservations', { signal, cache: 'no-store', headers: headers(s), params: { query: { after } } });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      const page = parseCustomerReservationPage(r.data);
      const seen = new Set<number>();
      for (const item of page.items) {
        if (seen.has(item.id)) throw new ServiceError(503);
        seen.add(item.id);
      }
      if (page.nextAfter < after) throw new ServiceError(503);
      return page;
    }),
    createCustomerReservation: (s: Session, body: CreateReservationInput) => bounded(async signal => {
      if (!validReservationInput(body)) throw new ServiceError(400);
      const r = await api.POST('/me/reservations', { signal, headers: writeHeaders(s), body });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      const result = parseCustomerReservation(r.data);
      if (result.offerId !== body.offerId || result.state !== 'requested' || result.quantity !== body.quantity ||
          result.contactName !== body.contactName || result.contactPhone !== body.phone) throw new ServiceError(503);
      return result;
    }),
    cancelCustomerReservation: (s: Session, id: number, body: CancelReservationInput) => bounded(async signal => {
      if (!storeId(id) || !isNonNilUuid(body.requestId) || !reservationInputRules.revision(body.expectedRevision)) throw new ServiceError(400);
      const r = await api.POST('/me/reservations/{id}/cancel', { signal, headers: writeHeaders(s), params: { path: { id } }, body });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      if (!r.data || r.data.id !== id || r.data.state !== 'cancelled' || !reservationInputRules.revision(r.data.revision)) throw new ServiceError(503);
      return r.data;
    }),
    merchantReservationWorkspace: (s: Session, store: number, after = 0): Promise<MerchantReservationWorkspace> => bounded(async signal => {
      if (!storeId(store) || !Number.isSafeInteger(after) || after < 0) throw new ServiceError(400);
      const r = await api.GET('/merchant/stores/{storeId}/reservations', { signal, cache: 'no-store', headers: writeHeaders(s), params: { path: { storeId: store }, query: { after } } });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      const workspace = parseMerchantReservationWorkspace(r.data, store);
      const seen = new Set<number>();
      for (const item of workspace.reservations) {
        if (seen.has(item.id)) throw new ServiceError(503);
        seen.add(item.id);
      }
      if (workspace.nextAfter < after) throw new ServiceError(503);
      return workspace;
    }),
    merchantReservationAttention: (s: Session, store: number): Promise<{ pendingCount: number }> => bounded(async signal => {
      if (!storeId(store)) throw new ServiceError(400);
      const r = await api.GET('/merchant/stores/{storeId}/reservation-attention', { signal, cache: 'no-store', headers: headers(s), params: { path: { storeId: store } } });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      const data = r.data as { pendingCount?: unknown } | undefined;
      if (!data || typeof data.pendingCount !== 'number' || !Number.isSafeInteger(data.pendingCount) || data.pendingCount < 0) throw new ServiceError(503);
      return { pendingCount: data.pendingCount };
    }),
    listCustomerReservationNotifications: (s: Session, before?: number): Promise<ReservationNotificationPage> => bounded(async signal => {
      if (before !== undefined && !storeId(before)) throw new ServiceError(400);
      const r = await api.GET('/me/reservation-notifications', { signal, cache: 'no-store', headers: headers(s), params: { query: before === undefined ? {} : { before } } });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      return parseReservationNotificationPage(r.data, before);
    }),
    readCustomerReservationNotification: (s: Session, id: number): Promise<ReservationNotification> => bounded(async signal => {
      if (!storeId(id)) throw new ServiceError(400);
      const r = await api.POST('/me/reservation-notifications/{id}/read', { signal, headers: writeHeaders(s), params: { path: { id } } });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      const item = parseReservationNotification(r.data);
      if (item.id !== id || !item.read) throw new ServiceError(503);
      return item;
    }),
    listMerchantReservationNotifications: (s: Session, store: number, before?: number): Promise<ReservationNotificationPage> => bounded(async signal => {
      if (!storeId(store) || before !== undefined && !storeId(before)) throw new ServiceError(400);
      const r = await api.GET('/merchant/stores/{storeId}/reservation-notifications', { signal, cache: 'no-store', headers: headers(s), params: { path: { storeId: store }, query: before === undefined ? {} : { before } } });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      const page = parseReservationNotificationPage(r.data, before);
      if (page.items.some(item => item.storeId !== store)) throw new ServiceError(503);
      return page;
    }),
    readMerchantReservationNotification: (s: Session, store: number, id: number): Promise<ReservationNotification> => bounded(async signal => {
      if (!storeId(store) || !storeId(id)) throw new ServiceError(400);
      const r = await api.POST('/merchant/stores/{storeId}/reservation-notifications/{id}/read', { signal, headers: writeHeaders(s), params: { path: { storeId: store, id } } });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      const item = parseReservationNotification(r.data);
      if (item.id !== id || item.storeId !== store || !item.read) throw new ServiceError(503);
      return item;
    }),
    createMerchantReservationOffer: (s: Session, store: number, body: CreateReservationOfferInput) => bounded(async signal => {
      if (!storeId(store) || !validOfferInput(body)) throw new ServiceError(400);
      const r = await api.POST('/merchant/stores/{storeId}/reservation-offers', { signal, headers: writeHeaders(s), params: { path: { storeId: store } }, body });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      const offer = parseMerchantReservationOffer(r.data);
      if (offer.storeId !== store || offer.categoryId !== body.categoryId || offer.capacity !== body.capacity) throw new ServiceError(503);
      return offer;
    }),
    updateMerchantReservationOffer: (s: Session, store: number, id: number, body: UpdateReservationOfferInput) => bounded(async signal => {
      if (!storeId(store) || !storeId(id) || !validOfferInput(body)) throw new ServiceError(400);
      const r = await api.PUT('/merchant/stores/{storeId}/reservation-offers/{offerId}', { signal, headers: writeHeaders(s), params: { path: { storeId: store, offerId: id } }, body });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      const result = parseMerchantReservationOffer(r.data);
      if (result.id !== id || result.storeId !== store || result.categoryId !== body.categoryId || result.capacity !== body.capacity) throw new ServiceError(503);
      return result;
    }),
    createMerchantReservationBlock: (s: Session, store: number, offer: number, body: CreateReservationBlockInput) => bounded(async signal => {
      if (!storeId(store) || !storeId(offer) || !validBlockTimes(body)) throw new ServiceError(400);
      const r = await api.POST('/merchant/stores/{storeId}/reservation-offers/{offerId}/blocks', { signal, headers: writeHeaders(s), params: { path: { storeId: store, offerId: offer } }, body });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      if (!r.data || r.data.offerId !== offer || !reservationInputRules.revision(r.data.availabilityRevision)) throw new ServiceError(503);
      return r.data;
    }),
    removeMerchantReservationBlock: (s: Session, store: number, offer: number, block: number, body: RemoveReservationBlockInput) => bounded(async signal => {
      if (!storeId(store) || !storeId(offer) || !storeId(block) || !isNonNilUuid(body.requestId) ||
          !reservationInputRules.revision(body.expectedRevision) || !reservationInputRules.revision(body.expectedAvailabilityRevision)) throw new ServiceError(400);
      const r = await api.POST('/merchant/stores/{storeId}/reservation-offers/{offerId}/blocks/{blockId}/remove', { signal, headers: writeHeaders(s), params: { path: { storeId: store, offerId: offer, blockId: block } }, body });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      if (!r.data || r.data.id !== block || r.data.offerId !== offer || r.data.active || !reservationInputRules.revision(r.data.availabilityRevision)) throw new ServiceError(503);
      return r.data;
    }),
    decideMerchantReservation: (s: Session, store: number, id: number, body: ReservationTransitionInput) => bounded(async signal => {
      if (!storeId(store) || !storeId(id) || !isNonNilUuid(body.requestId) || !reservationInputRules.revision(body.expectedRevision) ||
          !['confirm', 'decline', 'cancel'].includes(body.action) || !reservationInputRules.text(body.reason, 500, false) || body.action === 'decline' && !body.reason) throw new ServiceError(400);
      const r = await api.POST('/merchant/stores/{storeId}/reservations/{id}/decision', { signal, headers: writeHeaders(s), params: { path: { storeId: store, id } }, body });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      if (!r.data || r.data.id !== id || !reservationInputRules.revision(r.data.revision)) throw new ServiceError(503);
      return r.data;
    }),
  };
}
