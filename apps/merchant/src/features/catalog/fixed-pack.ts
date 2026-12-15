import { parseIntegerInput } from '@bthwani/api-client';

export type PackKind='mass'|'volume';
export type FixedPack={unit:string;stockQty:number;priceMinor:number};
type Result={ok:true;pack:FixedPack}|{ok:false;reason:'invalid'|'stock_remainder'|'price_remainder'|'range'};

// A fixed sale pack, not a variable-weight order or historical unit conversion.
// Use integer base quantities (g/ml) and atomic currency amounts throughout.
export function fixedPack(kind:PackKind,size:string,available:string,rate:string):Result{
 const sizeValue=parseIntegerInput(size,1,Number.MAX_SAFE_INTEGER);
 const availableValue=parseIntegerInput(available,0,Number.MAX_SAFE_INTEGER);
 const rateValue=parseIntegerInput(rate,0,Number.MAX_SAFE_INTEGER);
 if(sizeValue===null||availableValue===null||rateValue===null)return {ok:false,reason:'invalid'};
 const sizeBase=BigInt(sizeValue),stockBase=BigInt(availableValue);
 if(stockBase%sizeBase!==0n)return {ok:false,reason:'stock_remainder'};
 const priceNumerator=BigInt(rateValue)*sizeBase;
 if(priceNumerator%1000n!==0n)return {ok:false,reason:'price_remainder'};
 const count=stockBase/sizeBase,price=priceNumerator/1000n;
 if(count>2147483647n||price>BigInt(Number.MAX_SAFE_INTEGER))return {ok:false,reason:'range'};
 return {ok:true,pack:{unit:'عبوة '+sizeValue+(kind==='mass'?' غ':' مل'),stockQty:Number(count),priceMinor:Number(price)}};
}
