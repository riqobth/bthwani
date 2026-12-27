import type { ClientContext } from "../../client-context";
import type {Checkout,Order,ReviewedCheckout} from './contracts';
import type {Session} from '../identity/contracts';
import type { components } from "../../generated/api.generated.ts";
import { ServiceError } from "../../service-error";
import {
customerOrder,
parseReviewedCheckout,
reviewedOrder,
} from "./commerce-validation";
import { isNonNilUuid,record,storeId,validCurrencyCode } from "../../validation/primitives";
import { parseCheckoutPaymentReadiness } from "../finance/payment-readiness-validation";

type OrderPaymentAttempt = components["schemas"]["OrderPaymentAttempt"];
function validOrderPaymentRevision(value: unknown): value is string {
  return typeof value === "string" && /^[1-9][0-9]{0,18}$/.test(value) &&
    (value.length < 19 || value <= "9223372036854775807");
}

function parseOrderPaymentAttempt(value: unknown, id: number, requestId: string): OrderPaymentAttempt {
  if (!record(value) || Object.keys(value).length !== 7 || value.orderId !== id ||
      value.requestId !== requestId.toLowerCase()) throw new ServiceError(503);
  const { state, terms, holdEntryId, releaseEntryId, settlementEntryId } = value;
  if (state === "absent") {
    if (terms !== null || holdEntryId !== null || releaseEntryId !== null || settlementEntryId !== null)
      throw new ServiceError(503);
  } else {
    if ((state !== "held" && state !== "released" && state !== "settled") ||
        !record(terms) || Object.keys(terms).length !== 3 || !validOrderPaymentRevision(terms.revision) ||
        !storeId(terms.totalMinor) || !validCurrencyCode(terms.currency) || !storeId(holdEntryId))
      throw new ServiceError(503);
    if (state === "held" && (releaseEntryId !== null || settlementEntryId !== null) ||
        state === "released" && (!storeId(releaseEntryId) || releaseEntryId === holdEntryId || settlementEntryId !== null) ||
        state === "settled" && (!storeId(settlementEntryId) || settlementEntryId === holdEntryId || releaseEntryId !== null))
      throw new ServiceError(503);
  }
  return value as OrderPaymentAttempt;
}

export function checkoutOperations(context: ClientContext) {
  const { api, contexts, writeHeaders: baseWriteHeaders, customerOrderHeaders, bounded } = context;
  const writeHeaders=(s:Session)=>({...baseWriteHeaders(s),"X-BTHWANI-Delivery-Pin":"v1","X-BTHWANI-Measured-Quantity":"v1","X-BTHWANI-Campaign-Source":"v1"});
  return {
    checkoutPaymentReadiness: (id: number, currency: string) =>
      bounded(async signal => {
        if (!storeId(id) || !validCurrencyCode(currency)) throw new ServiceError(400);
        const r = await api.GET("/public/stores/{id}/checkout-payment-readiness", {
          signal, cache: "no-store", params: { path: { id }, query: { currency } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseCheckoutPaymentReadiness(r.data, id, currency);
      }),
    checkoutCashAvailability: (id: number, currency: string) =>
      bounded(async (signal) => {
        if (!storeId(id) || !/^[A-Z]{3}$/.test(currency)) throw new ServiceError(400);
        const r = await api.GET("/public/stores/{id}/checkout-cash-availability", {
          signal, params: { path: { id }, query: { currency } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const value: unknown = r.data;
        if (!record(value) || Object.keys(value).length !== 3 || value.storeId !== id ||
            value.currency !== currency || typeof value.cashAvailable !== "boolean") throw new ServiceError(503);
        return value.cashAvailable;
      }),
    activeCheckoutAttempt: (s: Session) =>
      bounded(async (signal) => {
        if (!contexts.has(s)) throw new ServiceError(400);
        const r = await api.GET("/orders/checkout-attempt", {
          signal,
          headers: writeHeaders(s),
          params: { query: { includeHandover: true } },
        });
        if (r.response.status === 404) return null;
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseReviewedCheckout(r.data);
      }),
    listCheckoutAttempts: (s: Session) =>
      bounded(async (signal) => {
        if (!contexts.has(s)) throw new ServiceError(400);
        const headers = writeHeaders(s);
        const r = await api.GET("/orders/checkout-attempts", {
          signal,
          headers,
        });
        // An older API may run during deployment. Recover its legacy attempt
        // without replaying any write or extending the read deadline.
        if (r.response.status === 404) {
          const legacy = await api.GET("/orders/checkout-attempt", {
            signal,
            headers,
            params: { query: { includeHandover: true } },
          });
          if (legacy.response.status === 404) return [];
          if (!legacy.response.ok)
            throw new ServiceError(legacy.response.status);
          return [parseReviewedCheckout(legacy.data)];
        }
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data) || r.data.length > 20)
          throw new ServiceError(503);
        const attempts = r.data.map((value) => parseReviewedCheckout(value));
        if (
          new Set(attempts.map((a) => a.storeId)).size !== attempts.length ||
          new Set(attempts.map((a) => a.requestId)).size !== attempts.length
        )
          throw new ServiceError(503);
        return attempts;
      }),
    checkoutJourney: (s: Session, journeyId?: string) =>
      bounded(async (signal) => {
        if (
          !contexts.has(s) ||
          (journeyId !== undefined && !isNonNilUuid(journeyId))
        )
          throw new ServiceError(400);
        const r = await api.GET("/orders/checkout-journey", {
          signal,
          headers: writeHeaders(s),
          params: { query: journeyId === undefined ? {} : { journeyId } },
        });
        if (
          r.response.status === 404 ||
          (r.response.status === 400 && journeyId === undefined)
        )
          return null;
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const raw = record(r.data) ? r.data : undefined;
        if (
          !raw ||
          !isNonNilUuid(raw.journeyId) ||
          (journeyId !== undefined &&
            raw.journeyId !== journeyId.toLowerCase()) ||
          !Array.isArray(raw.stores) ||
          raw.stores.length > 40
        )
          throw new ServiceError(503);
        const stores = raw.stores.map((value) => {
          if (
            !record(value) ||
            !isNonNilUuid(value.requestId) ||
            !storeId(value.storeId) ||
            (value.state !== "pending" &&
              value.state !== "closed" &&
              value.state !== "recorded") ||
            (value.state === "recorded"
              ? !storeId(value.orderId)
              : value.orderId !== null)
          )
            throw new ServiceError(503);
          return {
            requestId: value.requestId,
            storeId: value.storeId,
            state: value.state,
            orderId: value.orderId,
          };
        });
        if (
          new Set(stores.map((value) => value.requestId)).size !== stores.length
        )
          throw new ServiceError(503);
        return { journeyId: raw.journeyId, stores };
      }),
    checkoutJourneyHistory: (s: Session, beforeJourneyId?: string) =>
      bounded(async (signal) => {
        if (!contexts.has(s)) throw new ServiceError(400);
        if (beforeJourneyId !== undefined && !isNonNilUuid(beforeJourneyId))
          throw new ServiceError(400);
        const r = await api.GET("/orders/checkout-journeys", {
          signal,
          headers: writeHeaders(s),
          params: {
            query: {
              limit: 20,
              ...(beforeJourneyId ? { beforeJourneyId } : {}),
            },
          },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data) || r.data.length > 20)
          throw new ServiceError(503);
        return r.data.map((value) => {
          if (
            !record(value) ||
            !isNonNilUuid(value.journeyId) ||
            typeof value.createdAt !== "string" ||
            !Number.isFinite(Date.parse(value.createdAt)) ||
            !Array.isArray(value.stores) ||
            value.stores.length > 40
          )
            throw new ServiceError(503);
          const stores = value.stores.map((store) => {
            if (
              !record(store) ||
              !isNonNilUuid(store.requestId) ||
              !storeId(store.storeId) ||
              (store.state !== "pending" &&
                store.state !== "closed" &&
                store.state !== "recorded") ||
              (store.state === "recorded"
                ? !storeId(store.orderId)
                : store.orderId !== null)
            )
              throw new ServiceError(503);
            return {
              requestId: store.requestId,
              storeId: store.storeId,
              state: store.state,
              orderId: store.orderId,
            };
          });
          if (
            new Set(stores.map((store) => store.requestId)).size !==
            stores.length
          )
            throw new ServiceError(503);
          return {
            journeyId: value.journeyId,
            createdAt: value.createdAt,
            stores,
          };
        });
      }),
    saveCheckoutAttempt: (
      s: Session,
      body: ReviewedCheckout,
      journeyId?: string,
    ) =>
      bounded(async (signal) => {
        if (
          !contexts.has(s) ||
          (journeyId !== undefined && !isNonNilUuid(journeyId))
        )
          throw new ServiceError(400);
        const reviewed = parseReviewedCheckout(body, 400);
        const headers = writeHeaders(s);
        const r =
          journeyId === undefined
            ? await api.PUT("/orders/checkout-attempt", {
                signal,
                headers,
                body: reviewed,
              })
            : await api.PUT("/orders/checkout-journey", {
                signal,
                headers,
                body: reviewed,
                params: { query: { journeyId } },
              });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const saved = parseReviewedCheckout(r.data);
        if (JSON.stringify(saved) !== JSON.stringify(reviewed))
          throw new ServiceError(503);
        return saved;
      }),
    closeCheckoutAttempt: (s: Session, requestId: string) =>
      bounded(async (signal) => {
        if (!contexts.has(s) || !isNonNilUuid(requestId))
          throw new ServiceError(400);
        const r = await api.POST("/orders/checkout-attempt/{requestId}/close", {
          signal,
          headers: writeHeaders(s),
          params: { path: { requestId } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (
          !record(r.data) ||
          Object.keys(r.data).length !== 1 ||
          r.data.requestId !== requestId.toLowerCase()
        )
          throw new ServiceError(503);
      }),
    checkout: (s: Session, body: Checkout) =>
      bounded(async (signal) => {
        if (
          !contexts.has(s) ||
          !body.items.length ||
          body.items.some((i) => !i.expected)
        )
          throw new ServiceError(400);
        const reviewed = parseReviewedCheckout(body, 400);
        const r = await api.POST("/orders", {
          signal,
          headers: customerOrderHeaders(s),
          body: reviewed,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return reviewedOrder(r.data, reviewed);
      }),
    checkoutReceipt: (s: Session, body: Checkout) =>
      bounded(async (signal) => {
        if (
          !contexts.has(s) ||
          !isNonNilUuid(body.requestId) ||
          !body.items.length ||
          body.items.some((i) => !i.expected)
        )
          throw new ServiceError(400);
        const reviewed = parseReviewedCheckout(body, 400);
        const r = await api.GET("/orders/requests/{requestId}", {
          signal,
          headers: customerOrderHeaders(s),
          params: { path: { requestId: reviewed.requestId } },
        });
        // Absence is not proof of noncommit. Only the exact original command may be replayed.
        if (r.response.status === 404) return null;
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const receipt: unknown = r.data;
        if (
          !record(receipt) ||
          Object.keys(receipt).length !== 2 ||
          receipt.requestId !== reviewed.requestId
        )
          throw new ServiceError(503);
        return reviewedOrder(receipt.order, reviewed);
      }),
    customerOrderPaymentAttempt: (s: Session, id: number, requestId: string) =>
      bounded(async (signal) => {
        if (!contexts.has(s) || !storeId(id) || !isNonNilUuid(requestId)) throw new ServiceError(400);
        const r = await api.GET("/orders/{id}/payment-attempts/{requestId}", {
          signal, headers: customerOrderHeaders(s), params: { path: { id, requestId } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseOrderPaymentAttempt(r.data, id, requestId);
      }),
    pay: (s: Session, order: Order, requestId: string) =>
      bounded(async (signal) => {
        if (
          !contexts.has(s) ||
          !storeId(order.id) ||
          order.paymentStatus !== "unpaid" || !isNonNilUuid(requestId) ||
          !validOrderPaymentRevision(order.revision) || !storeId(order.totalMinor) || !validCurrencyCode(order.currency)
        )
          throw new ServiceError(400);
        const r = await api.POST("/orders/{id}/pay", {
          signal,
          headers: customerOrderHeaders(s),
          params: { path: { id: order.id } },
          body: { requestId, terms: { revision: order.revision, totalMinor: order.totalMinor, currency: order.currency } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const entry = r.data;
        if (
          !entry ||
          !storeId(entry.entryId) ||
          entry.referenceType !== "order_hold" ||
          entry.referenceId !== order.id ||
          entry.amountMinor !== order.totalMinor ||
          entry.currency !== order.currency
        )
          throw new ServiceError(503);
      }),
    cancel: (s: Session, order: Order) =>
      bounded(async (signal) => {
        if (!contexts.has(s) || !storeId(order.id)) throw new ServiceError(400);
        const r = await api.POST("/orders/{id}/cancel", {
          signal,
          headers: customerOrderHeaders(s),
          params: { path: { id: order.id } },
          body: { revision: order.revision },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const saved = customerOrder(r.data);
        if (saved.id !== order.id || saved.status !== "cancelled")
          throw new ServiceError(503);
      }),
  };
}
