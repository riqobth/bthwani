import type { ClientContext } from '../client-context';
import type { Session, StockLotBalance, StockLotAdjustmentInput, StockLotAdjustmentReceipt } from '../contracts';
import { ServiceError } from '../service-error';
import { isNonNilUuid, record, storeId, validDraftText } from '../validation/primitives';

const quantity = (v: unknown): v is number => Number.isInteger(v) && Number(v) > 0 && Number(v) <= 2147483647;
const reason = (v: unknown) => v === 'expired' || v === 'damaged' || v === 'count_difference';
function date(v: unknown) {
  if (typeof v !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(v) || v < '1900-01-01' || v > '2090-12-31') return false;
  const d = new Date(v + 'T00:00:00Z');
  return Number.isFinite(d.getTime()) && d.toISOString().slice(0, 10) === v;
}
export function validStockLotAdjustment(v: unknown): v is StockLotAdjustmentInput {
  return record(v) && Object.keys(v).length === 6 && isNonNilUuid(v.requestId) &&
    isNonNilUuid(v.stockId) && isNonNilUuid(v.lotId) && quantity(v.expectedQuantity) &&
    quantity(v.quantity) && v.quantity <= v.expectedQuantity && reason(v.reason);
}
function balance(v: unknown): StockLotBalance {
  if (!record(v) || !isNonNilUuid(v.id) || !isNonNilUuid(v.lotId) || !isNonNilUuid(v.stockId) ||
    (v.branchId !== null && !isNonNilUuid(v.branchId)) || typeof v.code !== 'string' || !v.code ||
    v.code.trim() !== v.code || Array.from(v.code).length > 80 || !validDraftText(v.code) ||
    (v.expiresOn !== null && !date(v.expiresOn)) || typeof v.unit !== 'string' || !v.unit ||
    !validDraftText(v.unit) || !quantity(v.quantity)) throw new ServiceError(503);
  return v as StockLotBalance;
}
export function stockLotOperations({api,headers,writeHeaders,bounded}:ClientContext) {
  return {
    stockLotBalances:(s:Session,id:number,itemId:number,before?:string)=>bounded(async signal=>{
      if(!storeId(id)||!storeId(itemId)||(before!==undefined&&!isNonNilUuid(before)))throw new ServiceError(400);
      const r=await api.GET('/stores/{id}/items/{itemId}/stock/lot-balances',{
        signal,headers:headers(s),params:{path:{id,itemId},query:{before}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      if(!Array.isArray(r.data)||r.data.length>100)throw new ServiceError(503);
      const rows=r.data.map(balance);
      if(new Set(rows.map(v=>v.id)).size!==rows.length||rows.some(v=>v.id===before))throw new ServiceError(503);
      return rows;
    }),
    adjustStockLot:(s:Session,id:number,itemId:number,input:StockLotAdjustmentInput)=>bounded(async signal=>{
      if(!storeId(id)||!storeId(itemId)||!validStockLotAdjustment(input))throw new ServiceError(400);
      const r=await api.POST('/stores/{id}/items/{itemId}/stock/lot-adjustments',{
        signal,headers:writeHeaders(s),params:{path:{id,itemId}},body:input});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const out=r.data;
      if(!out||out.requestId!==input.requestId||out.storeId!==id||out.itemId!==itemId||
        out.stockId!==input.stockId||out.lotId!==input.lotId||out.quantity!==input.quantity||
        out.remaining!==input.expectedQuantity-input.quantity||out.reason!==input.reason)throw new ServiceError(503);
      return out as StockLotAdjustmentReceipt;
    })
  };
}
