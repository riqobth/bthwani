import { measurementBase, parseIntegerInput, measuredPriceMinor, type MeasureUnit } from '@bthwani/api-client';
export { measurementBase,measurementInput,type MeasureUnit } from '@bthwani/api-client';

export type PackKind='mass'|'volume'|'length';
export type FixedPack={unit:string;stockQty:number;priceMinor:number};
type Result={ok:true;pack:FixedPack}|{ok:false;reason:'invalid'|'stock_remainder'|'price_remainder'|'range'};

export function fixedPack(kind:PackKind,size:string,available:string,rate:string,unit:MeasureUnit='base'):Result{
 const sizeValue=measurementBase(size,unit);
 const availableValue=measurementBase(available,unit);
 const rateValue=parseIntegerInput(rate,0,Number.MAX_SAFE_INTEGER);
 if(sizeValue===null||sizeValue===0||availableValue===null||rateValue===null)return {ok:false,reason:'invalid'};
 const sizeBase=BigInt(sizeValue),stockBase=BigInt(availableValue);
 if(stockBase%sizeBase!==0n)return {ok:false,reason:'stock_remainder'};
 const priceNumerator=BigInt(rateValue)*sizeBase;
 if(priceNumerator%1000n!==0n)return {ok:false,reason:'price_remainder'};
 const count=stockBase/sizeBase,price=measuredPriceMinor(rateValue,sizeValue);
 if(count>2147483647n||price===null)return {ok:false,reason:'range'};
 const base=kind==='mass'?'غ':kind==='volume'?'مل':'مم';
 return {ok:true,pack:{unit:'عبوة '+sizeValue+' '+base,stockQty:Number(count),priceMinor:price}};
}
