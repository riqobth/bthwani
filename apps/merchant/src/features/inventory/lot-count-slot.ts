import {validStockLotCountInput,type StockLotCountInput} from '@bthwani/api-client';
import {createCommandSlot} from '../command-slot';
import type {StockTransferStorage} from './stock-transfer-slot';
export type LotCountCommand={storeId:number;itemId:number;stockId:string;input:StockLotCountInput};
export function lotCountSlot(scope:string,root:string,storage:StockTransferStorage,environment?:string){
 return createCommandSlot<LotCountCommand>({
  prefix:'bthwani.merchant.lot-count.v1.',scope,entityKey:root,storage,environment,
  validate:(value):value is LotCountCommand=>{
   const v=value as LotCountCommand;
   return !!v&&typeof v==='object'&&Object.keys(v).length===4&&Number.isSafeInteger(v.storeId)&&v.storeId>0&&
    Number.isSafeInteger(v.itemId)&&v.itemId>0&&typeof v.stockId==='string'&&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(v.stockId)&&validStockLotCountInput(v.input);
  },
  requestId:v=>v.input.requestId,
 });
}
