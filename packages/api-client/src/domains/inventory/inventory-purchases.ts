import { parseReplenishmentEvidence } from "./replenishment-validation";
import { parsePurchaseReceiptHistory } from "./purchase-receipt-history-validation";
import type { ClientContext } from "../../client-context";
import type {PurchaseBatchInput,PurchaseDeliveryRejectionInput,PurchaseLotInput,PurchaseOrderInput,StockReceiptInput,SupplierInput} from './contracts';
import type {Session} from '../identity/contracts';
import { ServiceError } from "../../service-error";
import { isNonNilUuid, record, storeId } from "../../validation/primitives";
import {
  parsePurchaseOrder,
  parsePurchaseOrders,
  parseStockReceipt,
  parseSupplier,
  parseSuppliers,
  validPurchaseOrderInput,
  validStockMovementCursor,
  validStockReceiptInput,
  validSupplierInput,
} from "./stock-validation";
import { quantity, validLotCode } from "./inventory-primitives-validation";
import {
  validPurchaseBatchInput,
  parseBatch,
  validPurchaseLotInput,
  parsePurchaseLot,
  validRejectionInput,
  validRejection,
} from "./inventory-purchases-validation";

export function purchaseOperations({ api, headers, writeHeaders, bounded }: ClientContext) {
  return {
    purchaseBatches: (s: Session, id: number, before?: string) =>
      bounded(async (signal) => {
        if (!storeId(id) || (before !== undefined && !isNonNilUuid(before))) throw new ServiceError(400);
        const r = await api.GET('/stores/{id}/purchase-batches', {
          signal,
          headers: headers(s),
          params: { path: { id }, query: { before } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data) || r.data.length > 50) throw new ServiceError(503);
        const rows = r.data.map((v) => parseBatch(v, id));
        if (new Set(rows.map((v) => v.id)).size !== rows.length || rows.some((v) => v.id === before))
          throw new ServiceError(503);
        return rows;
      }),
    createPurchaseBatch: (s: Session, id: number, body: PurchaseBatchInput) =>
      bounded(async (signal) => {
        if (!storeId(id) || !validPurchaseBatchInput(body)) throw new ServiceError(400);
        const r = await api.POST('/stores/{id}/purchase-batches', {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const out = parseBatch(r.data, id);
        if (
          out.requestId !== body.requestId ||
          out.supplierId !== body.supplierId ||
          out.lines.length !== body.lines.length ||
          out.lines.some(
            (l) =>
              l.received !== 0 ||
              l.cancelled !== 0 ||
              !body.lines.some((x) => x.itemId === l.itemId && x.quantity === l.quantity),
          )
        )
          throw new ServiceError(503);
        return out;
      }),
    searchPurchaseLots: (s: Session, id: number, lotCode: string, before?: string) =>
      bounded(async (signal) => {
        if (!storeId(id) || !validLotCode(lotCode) || (before !== undefined && !isNonNilUuid(before)))
          throw new ServiceError(400);
        const r = await api.GET('/stores/{id}/purchase-lots/search', {
          signal,
          headers: headers(s),
          params: { path: { id }, query: { lotCode, before } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data) || r.data.length > 100) throw new ServiceError(503);
        const rows = r.data.map((v) => parsePurchaseLot(v));
        if (
          new Set(rows.map((v) => v.requestId)).size !== rows.length ||
          rows.some((v) => v.requestId === before || v.lotCode !== lotCode)
        )
          throw new ServiceError(503);
        return rows;
      }),
    purchaseLots: (s: Session, id: number, item: number, before?: string) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(item) || (before !== undefined && !isNonNilUuid(before)))
          throw new ServiceError(400);
        const r = await api.GET('/stores/{id}/items/{itemId}/stock/purchase-lots', {
          signal,
          headers: headers(s),
          params: { path: { id, itemId: item }, query: { before } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data) || r.data.length > 100) throw new ServiceError(503);
        const rows = r.data.map((v) => parsePurchaseLot(v, item));
        if (new Set(rows.map((v) => v.requestId)).size !== rows.length || rows.some((v) => v.requestId === before))
          throw new ServiceError(503);
        return rows;
      }),
    receivePurchaseLot: (s: Session, id: number, item: number, order: string, body: PurchaseLotInput) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(item) || !isNonNilUuid(order) || !validPurchaseLotInput(body))
          throw new ServiceError(400);
        const r = await api.POST('/stores/{id}/items/{itemId}/purchase-orders/{orderId}/lot-receipts', {
          signal,
          headers: writeHeaders(s),
          params: { path: { id, itemId: item, orderId: order } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!record(r.data)) throw new ServiceError(503);
        const lot = parsePurchaseLot(r.data.lot, item),
          receipt = parseStockReceipt(r.data.receipt);
        if (
          lot.requestId !== body.requestId ||
          lot.orderId !== order ||
          lot.stockId !== body.stockId ||
          lot.lotCode !== body.lotCode ||
          lot.expiresOn !== (body.expiresOn ?? null) ||
          lot.branchId !== (body.branchId ?? null) ||
          lot.quantity !== body.quantity ||
          lot.reference !== body.reference ||
          receipt.storeId !== id ||
          receipt.itemId !== item ||
          receipt.requestId !== body.requestId ||
          receipt.stockId !== body.stockId ||
          receipt.quantity !== body.quantity ||
          receipt.reference !== body.reference ||
          receipt.branchId !== body.branchId
        )
          throw new ServiceError(503);
        return receipt;
      }),
    suppliers: (s: Session, id: number, after?: string) =>
      bounded(async (signal) => {
        if (!storeId(id) || (after !== undefined && !isNonNilUuid(after))) throw new ServiceError(400);
        const r = await api.GET('/stores/{id}/suppliers', {
          signal,
          headers: headers(s),
          params: { path: { id }, query: { after } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const rows = parseSuppliers(r.data);
        if (rows.some((p) => p.storeId !== id || p.id === after) || new Set(rows.map((p) => p.id)).size !== rows.length)
          throw new ServiceError(503);
        return rows;
      }),
    createSupplier: (s: Session, id: number, body: SupplierInput) =>
      bounded(async (signal) => {
        if (!storeId(id) || !validSupplierInput(body)) throw new ServiceError(400);
        const r = await api.POST('/stores/{id}/suppliers', {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const out = parseSupplier(r.data);
        if (out.storeId !== id || out.requestId !== body.requestId || out.name !== body.name) throw new ServiceError(503);
        return out;
      }),
    setSupplierActive: (s: Session, id: number, supplierId: string, revision: string, active: boolean) =>
      bounded(async (signal) => {
        if (!storeId(id) || !isNonNilUuid(supplierId) || typeof active !== 'boolean' || !validStockMovementCursor(revision))
          throw new ServiceError(400);
        const r = await api.POST('/stores/{id}/suppliers/{supplierId}/status', {
          signal,
          headers: writeHeaders(s),
          params: { path: { id, supplierId } },
          body: { revision, active },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const out = parseSupplier(r.data);
        if (out.storeId !== id || out.id !== supplierId || out.active !== active) throw new ServiceError(503);
        return out;
      }),
    replenishmentEvidence: (s: Session, id: number, itemId: number) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId)) throw new ServiceError(400);
        const r=await api.GET('/stores/{id}/items/{itemId}/replenishment-evidence',{
          signal, headers:headers(s), params:{path:{id,itemId}},
        });
        if(!r.response.ok)throw new ServiceError(r.response.status);
        let evidence:ReturnType<typeof parseReplenishmentEvidence>;
        try { evidence=parseReplenishmentEvidence(r.data); } catch { throw new ServiceError(503); }
        if(evidence.storeId!==id||evidence.itemId!==itemId)throw new ServiceError(503);
        return evidence;
      }),
    purchaseOrders: (s: Session, id: number, itemId: number, before?: string) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId) || (before !== undefined && !isNonNilUuid(before)))
          throw new ServiceError(400);
        const r = await api.GET('/stores/{id}/items/{itemId}/purchase-orders', {
          signal,
          headers: headers(s),
          params: { path: { id, itemId }, query: { before } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const rows = parsePurchaseOrders(r.data);
        if (
          rows.some((p) => p.storeId !== id || p.itemId !== itemId || p.id === before) ||
          new Set(rows.map((p) => p.id)).size !== rows.length
        )
          throw new ServiceError(503);
        return rows;
      }),
    createPurchaseOrder: (s: Session, id: number, itemId: number, body: PurchaseOrderInput) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId) || !validPurchaseOrderInput(body)) throw new ServiceError(400);
        const r = await api.POST('/stores/{id}/items/{itemId}/purchase-orders', {
          signal,
          headers: writeHeaders(s),
          params: { path: { id, itemId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const order = parsePurchaseOrder(r.data);
        if (
          order.storeId !== id ||
          order.itemId !== itemId ||
          order.requestId !== body.requestId ||
          order.supplier !== body.supplier ||
          order.quantity !== body.quantity ||
          order.supplierId !== body.supplierId ||
          (body.reviewedStockId !== undefined && order.stockId !== body.reviewedStockId)
        )
          throw new ServiceError(503);
        return order;
      }),
    purchaseReceiptHistory:(s:Session,id:number,itemId:number,orderId:string,before?:string)=>
      bounded(async signal=>{
        if(!storeId(id)||!storeId(itemId)||!isNonNilUuid(orderId)||(before!==undefined&&!isNonNilUuid(before)))throw new ServiceError(400);
        const r=await api.GET('/stores/{id}/items/{itemId}/purchase-orders/{orderId}/received-deliveries',{
          signal,headers:headers(s),params:{path:{id,itemId,orderId},query:{before}},
        });
        if(!r.response.ok)throw new ServiceError(r.response.status);
        return parsePurchaseReceiptHistory(r.data,id,itemId,orderId,before);
      }),
    purchaseDeliveryRejections: (s: Session, id: number, itemId: number, orderId: string, before?: string) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId) || !isNonNilUuid(orderId) || (before !== undefined && !isNonNilUuid(before)))
          throw new ServiceError(400);
        const r = await api.GET('/stores/{id}/items/{itemId}/purchase-orders/{orderId}/rejections', {
          signal,
          headers: headers(s),
          params: { path: { id, itemId, orderId }, query: { before } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (
          !Array.isArray(r.data) ||
          r.data.length > 100 ||
          r.data.some((v) => !validRejection(v) || v.orderId !== orderId || v.requestId === before) ||
          new Set(r.data.map((v) => v.requestId)).size !== r.data.length
        )
          throw new ServiceError(503);
        return r.data;
      }),
    rejectPurchaseDelivery: (
      s: Session,
      id: number,
      itemId: number,
      orderId: string,
      body: PurchaseDeliveryRejectionInput,
    ) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId) || !isNonNilUuid(orderId) || !validRejectionInput(body))
          throw new ServiceError(400);
        const r = await api.POST('/stores/{id}/items/{itemId}/purchase-orders/{orderId}/rejections', {
          signal,
          headers: writeHeaders(s),
          params: { path: { id, itemId, orderId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const out = r.data;
        if (
          !validRejection(out) ||
          out.orderId !== orderId ||
          out.requestId !== body.requestId ||
          out.stockId !== body.stockId ||
          out.quantity !== body.quantity ||
          out.reference !== body.reference ||
          out.reason !== body.reason
        )
          throw new ServiceError(503);
        return out;
      }),
    cancelPurchaseOrder: (
      s: Session,
      id: number,
      itemId: number,
      orderId: string,
      body: { requestId: string; stockId: string; quantity: number },
    ) =>
      bounded(async (signal) => {
        if (
          !storeId(id) ||
          !storeId(itemId) ||
          !isNonNilUuid(orderId) ||
          !record(body) ||
          Object.keys(body).length !== 3 ||
          !isNonNilUuid(body.requestId) ||
          !isNonNilUuid(body.stockId) ||
          !quantity(body.quantity)
        )
          throw new ServiceError(400);
        const r = await api.POST('/stores/{id}/items/{itemId}/purchase-orders/{orderId}/cancel', {
          signal,
          headers: writeHeaders(s),
          params: { path: { id, itemId, orderId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const out = r.data;
        if (
          !record(out) ||
          Object.keys(out).length !== 5 ||
          out.requestId !== body.requestId ||
          out.orderId !== orderId ||
          out.stockId !== body.stockId ||
          out.cancelled !== body.quantity ||
          typeof out.recordedAt !== 'string' ||
          !Number.isFinite(Date.parse(out.recordedAt))
        )
          throw new ServiceError(503);
        return out;
      }),
    receivePurchaseOrder: (s: Session, id: number, itemId: number, orderId: string, body: StockReceiptInput) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId) || !isNonNilUuid(orderId) || !validStockReceiptInput(body))
          throw new ServiceError(400);
        const r = await api.POST('/stores/{id}/items/{itemId}/purchase-orders/{orderId}/receipts', {
          signal,
          headers: writeHeaders(s),
          params: { path: { id, itemId, orderId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const receipt = parseStockReceipt(r.data);
        if (
          receipt.storeId !== id ||
          receipt.itemId !== itemId ||
          receipt.requestId !== body.requestId ||
          receipt.stockId !== body.stockId ||
          receipt.branchId !== body.branchId ||
          receipt.quantity !== body.quantity ||
          receipt.reference !== body.reference
        )
          throw new ServiceError(503);
        return receipt;
      }),
  };
}
