import {parseReplenishmentEvidence} from '../validation/replenishment';
import {parseStockLotCountPage,parseStockLotCountReceipt,validStockLotCountInput} from '../validation/stock-lot-count';
import {parsePurchaseReceiptHistory} from '../validation/purchase-receipt-history';
import {parseCountApprovalHistory} from '../validation/count-approval-history';
import type { ClientContext } from '../client-context';
import type {
  BundleAssemblyInput,
  BundleAssemblyReceipt,
  PurchaseBatch,
  PurchaseBatchInput,
  PurchaseDeliveryRejection,
  PurchaseDeliveryRejectionInput,
  PurchaseLot,
  PurchaseLotInput,
  PurchaseOrderInput,
  Session,
  ShipmentExpiryReview,
  ShipmentLotPage,
  StockCountInput,
  StockLotAdjustmentInput,
  StockLotCountInput,
  StockLotAdjustmentReceipt,
  StockLotBalance,
  StockReceiptInput,
  StockShipmentInput,
  StockTransferInput,
  SupplierInput,
} from '../contracts';
import { ServiceError } from '../service-error';
import { isIsoDate as validIsoDate, isNonNilUuid, record, storeId, validDraftText } from '../validation/primitives';
import {
  parsePurchaseOrder,
  parsePurchaseOrders,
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
  parseSupplier,
  parseSuppliers,
  validPurchaseOrderInput,
  validStockCountInput,
  validStockMovementCursor,
  validStockReceiptInput,
  validStockShipmentInput,
  validStockTransferInput,
  validSupplierInput,
} from '../validation/stock';

const integer = (v: unknown, min: number, max: number): v is number =>
  typeof v === 'number' && Number.isSafeInteger(v) && v >= min && v <= max;
const quantity = (v: unknown): v is number => integer(v, 1, 2147483647);
const lowerUuid = (v: unknown): v is string => isNonNilUuid(v) && v === v.toLowerCase();
const lotReason = (v: unknown) => v === 'expired' || v === 'damaged' || v === 'count_difference';

function validLotCode(v: unknown): v is string {
  return typeof v === 'string' && !!v && v.trim() === v && Array.from(v).length <= 80 && validDraftText(v);
}

export function validPurchaseBatchInput(v: unknown): v is PurchaseBatchInput {
  if (
    !record(v) ||
    Object.keys(v).length !== 3 ||
    !isNonNilUuid(v.requestId) ||
    !isNonNilUuid(v.supplierId) ||
    !Array.isArray(v.lines) ||
    v.lines.length < 1 ||
    v.lines.length > 50
  )
    return false;
  const ids = new Set<number>();
  return v.lines.every((l) => {
    if (!record(l) || Object.keys(l).length !== 2 || !storeId(l.itemId) || !quantity(l.quantity) || ids.has(l.itemId))
      return false;
    ids.add(l.itemId);
    return true;
  });
}

function parseBatch(v: unknown, id: number): PurchaseBatch {
  if (
    !record(v) ||
    !isNonNilUuid(v.id) ||
    !isNonNilUuid(v.requestId) ||
    !isNonNilUuid(v.supplierId) ||
    v.storeId !== id ||
    typeof v.supplier !== 'string' ||
    !v.supplier ||
    Array.from(v.supplier).length > 120 ||
    !validDraftText(v.supplier) ||
    !Array.isArray(v.lines) ||
    v.lines.length < 1 ||
    v.lines.length > 50
  )
    throw new ServiceError(503);
  const items = new Set<number>(),
    orders = new Set<string>();
  for (const l of v.lines) {
    if (
      !record(l) ||
      !storeId(l.itemId) ||
      !isNonNilUuid(l.orderId) ||
      !isNonNilUuid(l.stockId) ||
      !quantity(l.quantity) ||
      typeof l.received !== 'number' ||
      !Number.isSafeInteger(l.received) ||
      l.received < 0 ||
      typeof l.cancelled !== 'number' ||
      !Number.isSafeInteger(l.cancelled) ||
      l.cancelled < 0 ||
      l.received + l.cancelled > l.quantity ||
      typeof l.unit !== 'string' ||
      !l.unit ||
      Array.from(l.unit).length > 40 ||
      !validDraftText(l.unit) ||
      items.has(l.itemId) ||
      orders.has(l.orderId)
    )
      throw new ServiceError(503);
    items.add(l.itemId);
    orders.add(l.orderId);
  }
  return v as PurchaseBatch;
}

export function validPurchaseLotInput(v: unknown): v is PurchaseLotInput {
  if (!record(v) || !validLotCode(v.lotCode) || (v.expiresOn !== undefined && !validIsoDate(v.expiresOn))) return false;
  const { lotCode, expiresOn, ...receipt } = v;
  return validStockReceiptInput(receipt);
}

export function parsePurchaseLot(v: unknown, item?: number): PurchaseLot {
  if (
    !record(v) ||
    !isNonNilUuid(v.requestId) ||
    !isNonNilUuid(v.orderId) ||
    !isNonNilUuid(v.stockId) ||
    !storeId(v.itemId) ||
    (item !== undefined && v.itemId !== item) ||
    !validLotCode(v.lotCode) ||
    (v.expiresOn !== null && !validIsoDate(v.expiresOn)) ||
    (v.branchId !== null && !isNonNilUuid(v.branchId)) ||
    !storeId(v.quantity) ||
    typeof v.reference !== 'string' ||
    !v.reference ||
    !validDraftText(v.reference) ||
    Array.from(v.reference).length > 120 ||
    typeof v.recordedAt !== 'string' ||
    !Number.isFinite(Date.parse(v.recordedAt))
  )
    throw new ServiceError(503);
  return v as PurchaseLot;
}

export function validStockLotAdjustment(v: unknown): v is StockLotAdjustmentInput {
  return (
    record(v) &&
    Object.keys(v).length === 6 &&
    isNonNilUuid(v.requestId) &&
    isNonNilUuid(v.stockId) &&
    isNonNilUuid(v.lotId) &&
    quantity(v.expectedQuantity) &&
    quantity(v.quantity) &&
    v.quantity <= v.expectedQuantity &&
    lotReason(v.reason)
  );
}

function parseLotBalance(v: unknown): StockLotBalance {
  if (
    !record(v) ||
    !isNonNilUuid(v.id) ||
    !isNonNilUuid(v.lotId) ||
    !isNonNilUuid(v.stockId) ||
    (v.branchId !== null && !isNonNilUuid(v.branchId)) ||
    !validLotCode(v.code) ||
    (v.expiresOn !== null && !validIsoDate(v.expiresOn)) ||
    typeof v.unit !== 'string' ||
    !v.unit ||
    !validDraftText(v.unit) ||
    !quantity(v.quantity)
  )
    throw new ServiceError(503);
  return v as StockLotBalance;
}

function validReviewedLots(lots: unknown[], next: unknown, after?: string): boolean {
  let previous = after ?? '';
  for (const lot of lots) {
    if (
      !record(lot) ||
      Object.keys(lot).length !== 5 ||
      !isNonNilUuid(lot.lotId) ||
      lot.lotId <= previous ||
      !validLotCode(lot.code) ||
      typeof lot.unit !== 'string' ||
      !lot.unit ||
      Array.from(lot.unit).length > 40 ||
      !validDraftText(lot.unit) ||
      !validIsoDate(lot.expiresOn) ||
      !quantity(lot.quantity)
    )
      return false;
    previous = lot.lotId;
  }
  return next === null || (lots.length === 100 && next === previous);
}

export function validBundleAssemblyInput(v: unknown): v is BundleAssemblyInput {
  return (
    record(v) &&
    Object.keys(v).every(k=>['requestId','recipeId','outputItemId','bundles','outputLotCode','branchId'].includes(k)) &&
    (!Object.hasOwn(v,'outputLotCode') || validLotCode(v.outputLotCode)) &&
    (!Object.hasOwn(v,'branchId') || lowerUuid(v.branchId)) &&
    lowerUuid(v.requestId) &&
    lowerUuid(v.recipeId) &&
    storeId(v.outputItemId) &&
    integer(v.bundles, 1, 10000)
  );
}

function parseAssemblyReceipt(v: unknown, store: number, request: string): BundleAssemblyReceipt {
  if (
    !record(v) ||
    Object.keys(v).length !== 6 + Number(Object.hasOwn(v,'lotTrace')) + Number(Object.hasOwn(v,'branchId')) ||
    (Object.hasOwn(v,'branchId') && !lowerUuid(v.branchId)) ||
    !validBundleAssemblyInput({
      requestId: v.requestId,
      recipeId: v.recipeId,
      outputItemId: v.outputItemId,
      bundles: v.bundles,
    }) ||
    v.storeId !== store ||
    v.requestId !== request ||
    !Array.isArray(v.movements) ||
    v.movements.length < 2 ||
    v.movements.length > 51
  )
    throw new ServiceError(503);
  const seen = new Set<string>();
  let incoming = 0;
  for (const m of v.movements) {
    if (
      !record(m) ||
      Object.keys(m).length !== 5 ||
      !lowerUuid(m.stockId) ||
      seen.has(m.stockId) ||
      !quantity(m.quantity) ||
      !integer(m.availableBefore, 0, 2147483647) ||
      !integer(m.availableAfter, 0, 2147483647)
    )
      throw new ServiceError(503);
    seen.add(m.stockId);
    if (m.kind === 'assembly_in') {
      incoming++;
      if (m.quantity !== v.bundles || m.availableAfter - m.availableBefore !== m.quantity) throw new ServiceError(503);
    } else if (m.kind !== 'assembly_out' || m.availableBefore - m.availableAfter !== m.quantity) {
      throw new ServiceError(503);
    }
  }
  if (incoming !== 1) throw new ServiceError(503);
  if (Object.hasOwn(v,'lotTrace')) {
    const trace=v.lotTrace;
    const validLot=(l:unknown):l is Record<string,unknown>=>record(l)&&lowerUuid(l.lotId)&&validLotCode(l.code)&&validIsoDate(l.expiresOn);
    if (!record(trace)||Object.keys(trace).length!==2||!validLot(trace.output)||Object.keys(trace.output).length!==3||
      !Array.isArray(trace.inputs)||trace.inputs.length<1||trace.inputs.length>100) throw new ServiceError(503);
    const ids=new Set([trace.output.lotId as string]), amounts=new Map<string,number>();
    let earliest='';
    for(const lot of trace.inputs){
      if(!validLot(lot)||Object.keys(lot).length!==5||!lowerUuid(lot.stockId)||!quantity(lot.quantity)||ids.has(lot.lotId as string)) throw new ServiceError(503);
      ids.add(lot.lotId as string);
      amounts.set(lot.stockId,(amounts.get(lot.stockId)??0)+lot.quantity);
      if(!earliest||(lot.expiresOn as string)<earliest)earliest=lot.expiresOn as string;
    }
    for(const m of v.movements)if(m.kind==='assembly_out'){
      if(amounts.get(m.stockId)!==m.quantity)throw new ServiceError(503);
      amounts.delete(m.stockId);
    }
    if(amounts.size||earliest!==trace.output.expiresOn)throw new ServiceError(503);
  }
  return v as BundleAssemblyReceipt;
}

export function inventoryOperations({ api, headers, writeHeaders, bounded }: ClientContext) {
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
    previewBundleAvailability: (s: Session, id: number, components: { itemId: number; quantity: number }[], branchId?: string) =>
      bounded(async (signal) => {
        if (
          !storeId(id) ||
          (branchId !== undefined && !lowerUuid(branchId)) ||
          !Array.isArray(components) ||
          components.length < 1 ||
          components.length > 50 ||
          components.some((c) => !c || !storeId(c.itemId) || !integer(c.quantity, 1, 10000)) ||
          new Set(components.map((c) => c.itemId)).size !== components.length
        )
          throw new ServiceError(400);
        const r = await api.POST('/stores/{id}/bundle-availability/preview', {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
          body: { components, ...(branchId ? { branchId } : {}) },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (
          !r.data ||
          Object.keys(r.data).length !== 1 ||
          !integer(r.data.maxBundles, 0, 2147483647)
        )
          throw new ServiceError(503);
        return r.data.maxBundles;
      }),
    assembleStoreBundle: (s: Session, id: number, input: BundleAssemblyInput) =>
      bounded(async (signal) => {
        if (!storeId(id) || !validBundleAssemblyInput(input)) throw new ServiceError(400);
        const r = await api.POST('/stores/{id}/bundle-assemblies', {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
          body: input,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const out = parseAssemblyReceipt(r.data, id, input.requestId);
        if (
          out.recipeId !== input.recipeId ||
          out.outputItemId !== input.outputItemId ||
          out.bundles !== input.bundles ||
          out.branchId !== input.branchId ||
          out.lotTrace?.output.code !== input.outputLotCode
        )
          throw new ServiceError(503);
        return out;
      }),
    bundleAssembly: (s: Session, id: number, requestId: string) =>
      bounded(async (signal) => {
        if (!storeId(id) || !lowerUuid(requestId)) throw new ServiceError(400);
        const r = await api.GET('/stores/{id}/bundle-assemblies/{requestId}', {
          signal,
          headers: headers(s),
          params: { path: { id, requestId } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseAssemblyReceipt(r.data, id, requestId);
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

function rejectionText(v: unknown, max: number): v is string {
  return typeof v === 'string' && v.length > 0 && Array.from(v).length <= max && v.trim() === v && validDraftText(v);
}

export function validRejectionInput(v: unknown): v is PurchaseDeliveryRejectionInput {
  return (
    record(v) &&
    Object.keys(v).length === 5 &&
    isNonNilUuid(v.requestId) &&
    isNonNilUuid(v.stockId) &&
    quantity(v.quantity) &&
    rejectionText(v.reference, 120) &&
    rejectionText(v.reason, 240)
  );
}

function validRejection(v: unknown): v is PurchaseDeliveryRejection {
  if (
    !record(v) ||
    Object.keys(v).length !== 7 ||
    !isNonNilUuid(v.orderId) ||
    typeof v.recordedAt !== 'string' ||
    !Number.isFinite(Date.parse(v.recordedAt))
  )
    return false;
  const { orderId: _orderId, recordedAt: _recordedAt, ...input } = v;
  return validRejectionInput(input);
}
