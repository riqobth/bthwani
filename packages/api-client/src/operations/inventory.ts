import type { ClientContext } from '../client-context';
import type {
  BundleAssemblyInput,
  BundleAssemblyReceipt,
  PurchaseBatch,
  PurchaseBatchInput,
  PurchaseLot,
  PurchaseLotInput,
  Session,
  ShipmentExpiryReview,
  StockLotAdjustmentInput,
  StockLotAdjustmentReceipt,
  StockLotBalance,
} from '../contracts';
import { ServiceError } from '../service-error';
import { isNonNilUuid, record, storeId, validDraftText } from '../validation/primitives';
import { parseStockReceipt, validStockReceiptInput } from '../validation/stock';

const integer = (v: unknown, min: number, max: number): v is number =>
  typeof v === 'number' && Number.isSafeInteger(v) && v >= min && v <= max;
const quantity = (v: unknown): v is number => integer(v, 1, 2147483647);
const lowerUuid = (v: unknown): v is string => isNonNilUuid(v) && v === v.toLowerCase();
const lotReason = (v: unknown) => v === 'expired' || v === 'damaged' || v === 'count_difference';

function validIsoDate(v: unknown): v is string {
  if (typeof v !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(v) || v < '1900-01-01' || v > '2090-12-31') return false;
  const d = new Date(v + 'T00:00:00Z');
  return Number.isFinite(d.getTime()) && d.toISOString().slice(0, 10) === v;
}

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

function parsePurchaseLot(v: unknown, item?: number): PurchaseLot {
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
    Object.keys(v).length === 4 &&
    lowerUuid(v.requestId) &&
    lowerUuid(v.recipeId) &&
    storeId(v.outputItemId) &&
    integer(v.bundles, 1, 10000)
  );
}

function parseAssemblyReceipt(v: unknown, store: number, request: string): BundleAssemblyReceipt {
  if (
    !record(v) ||
    Object.keys(v).length !== 6 ||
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
    previewBundleAvailability: (s: Session, id: number, components: { itemId: number; quantity: number }[]) =>
      bounded(async (signal) => {
        if (
          !storeId(id) ||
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
          body: { components },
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
          out.bundles !== input.bundles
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
  };
}
