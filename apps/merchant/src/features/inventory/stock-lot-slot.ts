import { validStockLotAdjustment, type StockLotAdjustmentInput } from '@bthwani/api-client';
import type { StockTransferStorage } from './stock-transfer-slot';

type Pending = { storeId: number; itemId: number; input: StockLotAdjustmentInput };
function valid(v: Pending) {
  return !!v && typeof v === 'object' && Object.keys(v).length === 3 &&
    Number.isSafeInteger(v.storeId) && v.storeId > 0 && Number.isSafeInteger(v.itemId) &&
    v.itemId > 0 && validStockLotAdjustment(v.input);
}
export function stockLotSlot(scope: string, root: string, storage: StockTransferStorage, environment?: string) {
  const key = 'bthwani.merchant.stock-lot.v1.' + (environment ? 'native.' + environment + '.' : '') + scope + '.' + root;
  function read(): Pending | 'unavailable' | null {
    try {
      const raw = storage.read(key);
      if (!raw) return null;
      const value = JSON.parse(raw) as Pending;
      return valid(value) ? value : 'unavailable';
    } catch { return 'unavailable'; }
  }
  return {
    read,
    write(value: Pending) {
      try { if (!valid(value)) return false; storage.write(key, JSON.stringify(value)); return true; }
      catch { return false; }
    },
    remove(requestId: string) {
      const current = read();
      if (!current || current === 'unavailable' || current.input.requestId !== requestId) return;
      try { storage.clear(key); } catch {}
    },
  };
}
