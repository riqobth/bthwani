import {
  parseStockLotCountPage,
  parseStockLotCountReceipt,
  validStockLotCountInput,
} from "./stock-lot-count-validation";
import { parseCountApprovalHistory } from "./count-approval-history-validation";
import type { ClientContext } from "../../client-context";
import type {Session} from '../identity/contracts';
import type {ShipmentExpiryReview,ShipmentLotPage,StockCountInput,StockLotAdjustmentInput,StockLotCountInput,StockLotAdjustmentReceipt,StockReceiptInput,StockShipmentInput,StockTransferInput,UnsafeLotStopInput} from './contracts';
import { ServiceError } from "../../service-error";
import {
  isIsoDate as validIsoDate,
  isNonNilUuid,
  record,
  storeId,
  validDraftText,
} from "../../validation/primitives";
import {
  parseStockCountReceipt,
  parseStockDetail,
  parseStockLocationBalances,
  parseStockMovementPage,
  parseStockReceipt,
  parseStockReservationPage,
  parseStockShipment,
  parseStockShipmentEvents,
  parseStockShipments,
  parseStockTransferReceipt,
  validStockCountInput,
  validStockMovementCursor,
  validStockReceiptInput,
  validStockShipmentInput,
  validStockTransferInput,
} from "./stock-validation";
import { validLotCode } from "./inventory-primitives-validation";
import {
  validStockLotAdjustment,
  validUnsafeLotStop,
  parseLotBalance,
  validReviewedLots,
} from "./inventory-lots-validation";

export function stockOperations({ api, headers, writeHeaders, bounded }: ClientContext) {
  return {
    stopUnsafeLot: (s:Session,id:number,itemId:number,input:UnsafeLotStopInput) =>
      bounded(async(signal)=>{
        if(!storeId(id)||!storeId(itemId)||!validUnsafeLotStop(input))throw new ServiceError(400);
        const r=await api.POST('/stores/{id}/items/{itemId}/stock/unsafe-lot-stops',{
          signal,headers:writeHeaders(s),params:{path:{id,itemId}},body:input});
        if(!r.response.ok)throw new ServiceError(r.response.status);
        const out=r.data;
        if(!out||out.requestId!==input.requestId||out.storeId!==id||out.itemId!==itemId||
          out.lotId!==input.lotId||out.reason!==input.reason)throw new ServiceError(503);
        return out;
      }),
    storeOrderStockReview: (s: Session, id: number, orderId: number, after?: string) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(orderId) || (after !== undefined && !isNonNilUuid(after)))
          throw new ServiceError(400);
        const r = await api.GET('/stores/{id}/orders/{orderId}/stock-review', {
          signal,
          headers: headers(s),
          params: { path: { id, orderId }, query: { after } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const page = r.data;
        if (
          !record(page) ||
          Object.keys(page).length !== 3 ||
          page.orderId !== orderId ||
          !Array.isArray(page.lots) ||
          page.lots.length > 100 ||
          (page.next !== null && !isNonNilUuid(page.next)) ||
          !validReviewedLots(page.lots, page.next, after)
        )
          throw new ServiceError(503);
        return page;
      }),
    stockLotBalances: (s: Session, id: number, itemId: number, before?: string) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId) || (before !== undefined && !isNonNilUuid(before)))
          throw new ServiceError(400);
        const r = await api.GET('/stores/{id}/items/{itemId}/stock/lot-balances', {
          signal,
          headers: headers(s),
          params: { path: { id, itemId }, query: { before } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data) || r.data.length > 100) throw new ServiceError(503);
        const rows = r.data.map(parseLotBalance);
        if (new Set(rows.map((v) => v.id)).size !== rows.length || rows.some((v) => v.id === before))
          throw new ServiceError(503);
        return rows;
      }),
    adjustStockLot: (s: Session, id: number, itemId: number, input: StockLotAdjustmentInput) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId) || !validStockLotAdjustment(input)) throw new ServiceError(400);
        const r = await api.POST('/stores/{id}/items/{itemId}/stock/lot-adjustments', {
          signal,
          headers: writeHeaders(s),
          params: { path: { id, itemId } },
          body: input,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const out = r.data;
        if (
          !out ||
          out.requestId !== input.requestId ||
          out.storeId !== id ||
          out.itemId !== itemId ||
          out.stockId !== input.stockId ||
          out.lotId !== input.lotId ||
          out.quantity !== input.quantity ||
          out.remaining !== input.expectedQuantity - input.quantity ||
          out.reason !== input.reason
        )
          throw new ServiceError(503);
        return out as StockLotAdjustmentReceipt;
      }),
    stockLotCountPage: (s: Session, id: number, itemId: number, stockId: string, after?: string) =>
      bounded(async (signal) => {
        if (!storeId(id)||!storeId(itemId)||!isNonNilUuid(stockId)||(after!==undefined&&!isNonNilUuid(after))) throw new ServiceError(400);
        const r=await api.GET('/stores/{id}/items/{itemId}/stock/{stockId}/count-lots',{
          signal,headers:headers(s),params:{path:{id,itemId,stockId},query:{after}},
        });
        if(!r.response.ok)throw new ServiceError(r.response.status);
        return parseStockLotCountPage(r.data,stockId,after);
      }),
    countStockLot: (s: Session, id: number, itemId: number, stockId: string, input: StockLotCountInput) =>
      bounded(async (signal) => {
        if(!storeId(id)||!storeId(itemId)||!isNonNilUuid(stockId)||!validStockLotCountInput(input))throw new ServiceError(400);
        const r=await api.POST('/stores/{id}/items/{itemId}/stock/{stockId}/count-lots',{
          signal,headers:writeHeaders(s),params:{path:{id,itemId,stockId}},body:input,
        });
        if(!r.response.ok)throw new ServiceError(r.response.status);
        return parseStockLotCountReceipt(r.data,id,itemId,stockId,input);
      }),
    stockShipmentLots: (s: Session, id: number, itemId: number, shipmentId: string, after?: string) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId) || !isNonNilUuid(shipmentId) || (after !== undefined && !isNonNilUuid(after)))
          throw new ServiceError(400);
        const r = await api.GET('/stores/{id}/items/{itemId}/stock/shipments/{shipmentId}/lots', {
          signal, headers: headers(s), params: { path: { id, itemId, shipmentId }, query: { after } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const page = r.data;
        if (!record(page) || page.shipmentId !== shipmentId || !Array.isArray(page.lots) || page.lots.length > 100 ||
          !Number.isInteger(page.untracked) || page.untracked < 0 || page.untracked > 2147483647 ||
          (page.next !== null && !isNonNilUuid(page.next))) throw new ServiceError(503);
        let previous = after ?? '';
        for (const lot of page.lots) {
          if (!record(lot) || !isNonNilUuid(lot.lotId) || lot.lotId <= previous ||
            !validLotCode(lot.code) || typeof lot.unit !== 'string' || !lot.unit || Array.from(lot.unit).length > 40 || !validDraftText(lot.unit) ||
            (lot.expiresOn !== null && !validIsoDate(lot.expiresOn)) ||
            !Number.isInteger(lot.quantity) || lot.quantity < 1 || lot.quantity > 2147483647) throw new ServiceError(503);
          previous = lot.lotId;
        }
        if (page.next !== null && (page.lots.length !== 100 || page.next !== previous)) throw new ServiceError(503);
        return page as ShipmentLotPage;
      }),
    stockShipmentExpiryReview: (s: Session, id: number, itemId: number, shipmentId: string, after?: string) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId) || !isNonNilUuid(shipmentId) || (after !== undefined && !isNonNilUuid(after)))
          throw new ServiceError(400);
        const r = await api.GET('/stores/{id}/items/{itemId}/stock/shipments/{shipmentId}/expiry-review', {
          signal,
          headers: headers(s),
          params: { path: { id, itemId, shipmentId }, query: { after } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const page = r.data;
        if (
          !record(page) ||
          Object.keys(page).length !== 3 ||
          page.shipmentId !== shipmentId ||
          !Array.isArray(page.lots) ||
          page.lots.length > 100 ||
          (page.next !== null && !isNonNilUuid(page.next)) ||
          !validReviewedLots(page.lots, page.next, after)
        )
          throw new ServiceError(503);
        return page as ShipmentExpiryReview;
      }),
    stockShipmentEvents: (s: Session, id: number, itemId: number, shipmentId: string, before?: string) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId) || !isNonNilUuid(shipmentId) || (before !== undefined && !isNonNilUuid(before)))
          throw new ServiceError(400);
        const r = await api.GET('/stores/{id}/items/{itemId}/stock/shipments/{shipmentId}/events', {
          signal,
          headers: headers(s),
          params: { path: { id, itemId, shipmentId }, query: { before } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const rows = parseStockShipmentEvents(r.data);
        if (rows.some((p) => p.requestId === before) || new Set(rows.map((p) => p.requestId)).size !== rows.length)
          throw new ServiceError(503);
        return rows;
      }),
    stockShipments: (s: Session, id: number, itemId: number, before?: string) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId) || (before !== undefined && !isNonNilUuid(before)))
          throw new ServiceError(400);
        const r = await api.GET('/stores/{id}/items/{itemId}/stock/shipments', {
          signal,
          headers: headers(s),
          params: { path: { id, itemId }, query: { before } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const rows = parseStockShipments(r.data);
        if (
          rows.some((p) => p.storeId !== id || p.itemId !== itemId || p.id === before) ||
          new Set(rows.map((p) => p.id)).size !== rows.length
        )
          throw new ServiceError(503);
        return rows;
      }),
    recordStockShipment: (s: Session, id: number, itemId: number, body: StockShipmentInput) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId) || !validStockShipmentInput(body)) throw new ServiceError(400);
        const r = await api.POST('/stores/{id}/items/{itemId}/stock/shipments', {
          signal,
          headers: writeHeaders(s),
          params: { path: { id, itemId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const out = parseStockShipment(r.data);
        if (
          out.storeId !== id ||
          out.itemId !== itemId ||
          (body.action === 'dispatch'
            ? out.id !== body.requestId ||
              out.stockId !== body.stockId ||
              out.branchId !== body.branchId ||
              out.quantity !== body.quantity ||
              out.reference !== body.reference
            : out.id !== body.shipmentId)
        )
          throw new ServiceError(503);
        return out;
      }),
    stockDetail: (s: Session, id: number, itemId: number) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId)) throw new ServiceError(400);
        const r = await api.GET('/stores/{id}/items/{itemId}/stock', {
          signal,
          headers: headers(s),
          params: { path: { id, itemId } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const detail = parseStockDetail(r.data);
        if (detail.storeId !== id || detail.itemId !== itemId) throw new ServiceError(503);
        return detail;
      }),
    countApprovalHistory: (s:Session,id:number,itemId:number,stockId:string,before?:string)=>
      bounded(async signal=>{
        if(!storeId(id)||!storeId(itemId)||!isNonNilUuid(stockId)||(before!==undefined&&!validStockMovementCursor(before)))throw new ServiceError(400);
        const r=await api.GET('/stores/{id}/items/{itemId}/stock/{stockId}/count-approvals',{
          signal,headers:headers(s),params:{path:{id,itemId,stockId},query:{before}},
        });
        if(!r.response.ok)throw new ServiceError(r.response.status);
        return parseCountApprovalHistory(r.data,id,itemId,stockId,before);
      }),
    stockMovements: (s: Session, id: number, itemId: number, stockId: string, before: string) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId) || !isNonNilUuid(stockId) || !validStockMovementCursor(before))
          throw new ServiceError(400);
        const r = await api.GET('/stores/{id}/items/{itemId}/stock/movements', {
          signal,
          headers: headers(s),
          params: { path: { id, itemId }, query: { before } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const page = parseStockMovementPage(r.data, before);
        if (page.storeId !== id || page.itemId !== itemId || page.stockId !== stockId) throw new ServiceError(503);
        return page;
      }),
    stockReservations: (s: Session, id: number, itemId: number, stockId: string, before: number) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId) || !isNonNilUuid(stockId) || !storeId(before)) throw new ServiceError(400);
        const r = await api.GET('/stores/{id}/items/{itemId}/stock/reservations', {
          signal,
          headers: headers(s),
          params: { path: { id, itemId }, query: { before: String(before) } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const page = parseStockReservationPage(r.data, before);
        if (page.storeId !== id || page.itemId !== itemId || page.stockId !== stockId) throw new ServiceError(503);
        return page;
      }),
    stockLocations: (s: Session, id: number, itemId: number) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId)) throw new ServiceError(400);
        const r = await api.GET('/stores/{id}/items/{itemId}/stock/locations', {
          signal,
          headers: headers(s),
          params: { path: { id, itemId } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const current = parseStockLocationBalances(r.data);
        if (current.storeId !== id || current.itemId !== itemId) throw new ServiceError(503);
        return current;
      }),
    receiveStock: (s: Session, id: number, itemId: number, body: StockReceiptInput) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId) || !validStockReceiptInput(body)) throw new ServiceError(400);
        const r = await api.POST('/stores/{id}/items/{itemId}/stock/receipts', {
          signal,
          headers: writeHeaders(s),
          params: { path: { id, itemId } },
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
    countStock: (s: Session, id: number, itemId: number, body: StockCountInput) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId) || !validStockCountInput(body)) throw new ServiceError(400);
        const r = await api.POST('/stores/{id}/items/{itemId}/stock/count', {
          signal,
          headers: writeHeaders(s),
          params: { path: { id, itemId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const receipt = parseStockCountReceipt(r.data);
        if (
          receipt.storeId !== id ||
          receipt.itemId !== itemId ||
          receipt.requestId !== body.requestId ||
          receipt.stockId !== body.stockId ||
          receipt.branchId !== body.branchId ||
          receipt.expectedMovement !== body.expectedMovement ||
          receipt.reason !== body.reason ||
          receipt.physicalQty !== body.physicalQty
        )
          throw new ServiceError(503);
        return receipt;
      }),
    transferStock: (s: Session, id: number, itemId: number, stockId: string, body: StockTransferInput) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId) || !isNonNilUuid(stockId) || !validStockTransferInput(body))
          throw new ServiceError(400);
        const r = await api.POST('/stores/{id}/items/{itemId}/stock/locations', {
          signal,
          headers: writeHeaders(s),
          params: { path: { id, itemId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const receipt = parseStockTransferReceipt(r.data);
        if (
          receipt.storeId !== id ||
          receipt.itemId !== itemId ||
          receipt.stockId !== stockId ||
          receipt.requestId !== body.requestId ||
          receipt.branchId !== body.branchId ||
          receipt.direction !== body.direction ||
          receipt.quantity !== body.quantity
        )
          throw new ServiceError(503);
        return receipt;
      }),
  };
}
