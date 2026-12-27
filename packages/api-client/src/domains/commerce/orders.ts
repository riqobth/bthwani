import type { ClientContext } from "../../client-context";
import type {AfterDeliveryReason,CustomerOrderFilter,OrderPage,OrderPageFilter,StoreOrderActivity,StorePerformance,StorePerformanceDays,OrderTransitionInput,ReturnInspectionInput} from './contracts';
import type {StoreStockPriorities} from '../inventory/contracts';
import type {Session} from '../identity/contracts';
import { ServiceError } from "../../service-error";
import {
customerOrder,
isReviewReason,
parseAfterDeliveryReview,
parseOrder,
parseOrderPage,
parseOrders,
parseReturnInspection,
} from "./commerce-validation";
import {
  parseOperatorPlatformAnalytics,
  parseStorePerformance,
  parseStoreStockPriorities,
  validStorePerformanceDays,
} from "../../read-models/analytics-validation";
import { storeId } from "../../validation/primitives";
import {validCustomerOrderSearch} from "./customer-order-search-validation";
import {parseOperatorExpiredOfferAttention} from '../catalog/operator-expired-offer-attention-validation';
import type {OperatorExpiredOfferAttention} from '../catalog/contracts';
import {parseStoreOrderAttention} from "./store-order-attention-validation";
import { validReturnInspectionInput } from "./return-inspection-validation";
import {parseOperatorOrderItems} from "./operator-order-items-validation";
import {validOperatorOrderMonitorFilters,validOperatorOrderMonitorPage,type OperatorOrderMonitorFilters,type OperatorOrderMonitorPage} from "./operator-order-monitor-validation";
export type {OperatorOrderMonitorRow,OperatorOrderMonitorPage,OperatorOrderMonitorFilters} from "./operator-order-monitor-validation";
export function ordersOperations(context: ClientContext) {
  const { api, headers: sessionHeaders, contexts, writeHeaders: sessionWriteHeaders, customerOrderHeaders: sessionCustomerHeaders, bounded } = context;
  const packHeader={"X-BTHWANI-Pack-Measurement":"v1","X-BTHWANI-Delivery-Pin":"v1","X-BTHWANI-Measured-Quantity":"v1"};
  const headers=(s:Session)=>({...sessionHeaders(s),...packHeader});
  const writeHeaders=(s:Session)=>({...sessionWriteHeaders(s),...packHeader});
  const customerOrderHeaders=(s:Session)=>({...sessionCustomerHeaders(s),...packHeader});
  return {
    operatorExpiredOfferAttention:(s:Session)=>bounded(async(signal):Promise<OperatorExpiredOfferAttention>=>{
      const r=await api.GET("/operator/orders/expired-offer-attention",{signal,headers:headers(s)});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return parseOperatorExpiredOfferAttention(r.data);
    }),
    operatorOrderItems:(s:Session,id:number)=>bounded(async(signal)=>{
      if(!storeId(id))throw new ServiceError(400);
      const r=await api.GET("/operator/orders/{id}/items",{signal,headers:headers(s),params:{path:{id}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return parseOperatorOrderItems(r.data,id);
    }),
    operatorOrderMonitor:(s:Session,filters:OperatorOrderMonitorFilters={})=>bounded(async(signal):Promise<OperatorOrderMonitorPage>=>{
      if(!validOperatorOrderMonitorFilters(filters))throw new ServiceError(400);
      const r=await api.GET("/operator/orders/monitor",{signal,headers:headers(s),params:{query:filters}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const page=r.data;
      if(!validOperatorOrderMonitorPage(page,filters))throw new ServiceError(503);
      return page;
    }),
    storeOrderActivity: (s: Session, id: number) =>
      bounded(async (signal): Promise<StoreOrderActivity> => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/order-activity", {
          signal, headers: headers(s), params: { path: { id } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const v = r.data;
        const statuses = ["pending","accepted","ready","completed","cancelled","rejected"] as const;
        if (!v || Object.keys(v).length!==4 || v.storeId !== id || !Number.isFinite(Date.parse(v.from)) ||
          !Number.isFinite(Date.parse(v.until)) || Date.parse(v.until)-Date.parse(v.from)!==604800000 ||
          !v.counts || Object.keys(v.counts).length!==statuses.length ||
          statuses.some(key=>!Number.isSafeInteger(v.counts[key])||v.counts[key]<0)) throw new ServiceError(503);
        return v;
      }),
    storePerformance: (s: Session, id: number, days: StorePerformanceDays) =>
      bounded(async (signal): Promise<StorePerformance> => {
        if (!storeId(id) || !validStorePerformanceDays(days)) throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/performance", {
          signal, headers: headers(s), params: { path: { id }, query: { days } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseStorePerformance(r.data, id, days);
      }),
    storeStockPriorities: (s: Session, id: number, days: StorePerformanceDays) =>
      bounded(async (signal): Promise<StoreStockPriorities> => {
        if (!storeId(id) || !validStorePerformanceDays(days)) throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/stock-priorities", {
          signal, headers: headers(s), params: { path: { id }, query: { days } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseStoreStockPriorities(r.data, id, days);
      }),
    operatorPlatformAnalytics: (s: Session, days: StorePerformanceDays) =>
      bounded(async (signal) => {
        if (!validStorePerformanceDays(days)) throw new ServiceError(400);
        const r = await api.GET("/operator/analytics/summary", {
          signal, headers: headers(s), params: { query: { days } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseOperatorPlatformAnalytics(r.data, days);
      }),
    storeOrders: (s: Session, id: number) =>
      bounded(async (signal) => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/orders", {
          signal,
          headers: headers(s),
          params: {
            path: { id },
            query: {
              includeAfterDeliveryReview: true,
              includeReturnInspection: true,
            },
          },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const rows = parseOrders(r.data);
        if (rows.some((order) => order.storeId !== id))
          throw new ServiceError(503);
        return rows;
      }),
    storeOrderAttention:(s:Session,id:number)=>bounded(async(signal)=>{
      if(!storeId(id))throw new ServiceError(400);
      const r=await api.GET('/stores/{id}/orders/attention',{signal,headers:headers(s),params:{path:{id}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return parseStoreOrderAttention(r.data,id);
    }),
    storeOrderSummary:(s:Session,id:number)=>bounded(async(signal)=>{
      if(!storeId(id))throw new ServiceError(400);
      const r=await api.GET('/stores/{id}/orders/summary',{signal,headers:headers(s),params:{path:{id}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const v=r.data;
      if(!v||v.storeId!==id||Object.keys(v).length!==5||typeof v.asOf!=='string'||
       !Number.isFinite(Date.parse(v.asOf))||![v.pending,v.accepted,v.ready].every(n=>Number.isSafeInteger(n)&&n>=0)||
       !Number.isSafeInteger(v.pending+v.accepted+v.ready))throw new ServiceError(503);
      return v;
    }),
    storeOrderPage: (
      s: Session,
      id: number,
      state: OrderPageFilter,
      before?: number,
    ) =>
      bounded(async (signal): Promise<OrderPage> => {
        if (
          !storeId(id) ||
          !["all", "active", "past", "follow_up", "pending"].includes(state) ||
          (before !== undefined && !storeId(before))
        )
          throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/orders/page", {
          signal,
          headers: headers(s),
          params: {
            path: { id },
            query: { state, ...(before === undefined ? {} : { before }) },
          },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const page = parseOrderPage(r.data, state, before, parseOrder);
        if (page.items.some((order) => order.storeId !== id))
          throw new ServiceError(503);
        return page;
      }),
    storeOrderByID: (s: Session, id: number, orderId: number) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(orderId)) throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/orders/{orderId}", {
          signal,
          headers: headers(s),
          params: { path: { id, orderId } },
        });
        if (r.response.status === 404) return null;
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const order = parseOrder(r.data);
        if (order.id !== orderId || order.storeId !== id)
          throw new ServiceError(503);
        return order;
      }),
    transitionStoreOrder: (
      s: Session,
      id: number,
      orderId: number,
      body: OrderTransitionInput,
    ) =>
      bounded(async (signal) => {
        if (
          !storeId(id) ||
          !storeId(orderId) ||
          !/^[1-9][0-9]{0,18}$/.test(body.revision) ||
          ![
            "accept",
            "reject",
            "mark_ready",
            "complete",
            "authorize",
            "reoffer",
            "replace_expired_lots",
          ].includes(body.action)
        )
          throw new ServiceError(400);
        const r = await api.POST("/stores/{id}/orders/{orderId}/transition", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id, orderId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const saved = parseOrder(r.data);
        if (saved.id !== orderId || saved.storeId !== id)
          throw new ServiceError(503);
        return saved;
      }),
    customerOrders: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET("/orders", {
          signal,
          headers: customerOrderHeaders(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseOrders(r.data, customerOrder);
      }),
    customerOrderPage: (
      s: Session,
      state: CustomerOrderFilter,
      before?: number,
      search?: string,
      handover?: "delivery" | "pickup",
    ) =>
      bounded(async (signal): Promise<OrderPage> => {
        if (
          !contexts.has(s) ||
          !["all", "active", "past"].includes(state) ||
          (before !== undefined && !storeId(before)) ||
          (search !== undefined && !validCustomerOrderSearch(search)) ||
          (handover !== undefined && handover !== "delivery" && handover !== "pickup")
        )
          throw new ServiceError(400);
        const r = await api.GET("/orders/page", {
          signal,
          headers: customerOrderHeaders(s),
          params: {
            query: { state, ...(before === undefined ? {} : { before }), ...(search === undefined ? {} : { search }), ...(handover === undefined ? {} : { handover }) },
          },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const page = parseOrderPage(r.data, state, before, customerOrder);
        if (handover !== undefined && page.items.some(order => order.handoverMethod !== handover))
          throw new ServiceError(503);
        return page;
      }),
    customerOrderByID: (
      s: Session,
      id: number,
      includeAfterDeliveryReview = false,
      includeReturnInspection = false,
    ) =>
      bounded(async (signal) => {
        if (!contexts.has(s) || !storeId(id)) throw new ServiceError(400);
        const r = await api.GET("/orders/{id}", {
          signal,
          headers: customerOrderHeaders(s),
          params: {
            path: { id },
            ...(includeAfterDeliveryReview || includeReturnInspection
              ? {
                  query: {
                    includeAfterDeliveryReview,
                    includeReturnInspection,
                  },
                }
              : {}),
          },
        });
        if (r.response.status === 404) return null;
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const order = customerOrder(r.data);
        if (order.id !== id) throw new ServiceError(503);
        return order;
      }),
    reportAfterDeliveryReview: (
      s: Session,
      id: number,
      reason: AfterDeliveryReason,
    ) =>
      bounded(async (signal) => {
        if (!contexts.has(s) || !storeId(id) || !isReviewReason(reason))
          throw new ServiceError(400);
        const r = await api.PUT("/orders/{id}/after-delivery-review", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
          body: { reason },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const info = parseAfterDeliveryReview(r.data);
        if (info.orderId !== id || info.reason !== reason)
          throw new ServiceError(503);
        return info;
      }),
    acknowledgeAfterDeliveryReview: (s: Session, id: number, orderId: number) =>
      bounded(async (signal) => {
        if (!contexts.has(s) || !storeId(id) || !storeId(orderId))
          throw new ServiceError(400);
        const r = await api.PUT(
          "/stores/{id}/orders/{orderId}/after-delivery-review",
          {
            signal,
            headers: writeHeaders(s),
            params: { path: { id, orderId } },
            body: { action: "acknowledge" },
          },
        );
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const info = parseAfterDeliveryReview(r.data);
        if (info.orderId !== orderId || info.acknowledgedAt === null)
          throw new ServiceError(503);
        return info;
      }),
    recordReturnInspection: (
      s: Session,
      id: number,
      orderId: number,
      itemId: number,
      body: ReturnInspectionInput,
    ) =>
      bounded(async (signal) => {
        if (
          !contexts.has(s) ||
          !storeId(id) ||
          !storeId(orderId) ||
          !storeId(itemId) ||
          !validReturnInspectionInput(body)
        )
          throw new ServiceError(400);
        const r = await api.PUT(
          "/stores/{id}/orders/{orderId}/returns/{itemId}",
          {
            signal,
            headers: writeHeaders(s),
            params: { path: { id, orderId, itemId } },
            body,
          },
        );
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const row = parseReturnInspection(r.data);
        if (
          row.orderId !== orderId ||
          row.itemId !== itemId ||
          (body.measurement !== undefined && row.quantity !== 1) ||
          (body.action === "receive"
            ? row.quantity !== (body.measurement ? 1 : body.quantity)
            : row.condition !== body.condition)
        )
          throw new ServiceError(503);
        return row;
      }),
  };
}
