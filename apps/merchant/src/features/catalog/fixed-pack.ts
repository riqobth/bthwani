import { normalizeDecimalDigits, parseIntegerInput, measuredPriceMinor, trimTrailingZeros } from '@bthwani/api-client';

export type PackKind='mass'|'volume'|'length';
export type MeasureUnit='base'|'standard';
export type FixedPack={unit:string;stockQty:number;priceMinor:number};
type Result={ok:true;pack:FixedPack}|{ok:false;reason:'invalid'|'stock_remainder'|'price_remainder'|'range'};

// A fixed sale pack, not a variable-weight order or historical unit conversion.
// Use integer base quantities (g/ml/mm) and atomic currency amounts throughout.
export function measurementBase(raw:string,unit:MeasureUnit):number|null{
 if(unit==='base')return parseIntegerInput(raw,0,Number.MAX_SAFE_INTEGER);
 const value=normalizeDecimalDigits(raw.trim());
 const match=/^([0-9]{1,16})(?:[.٫]([0-9]{1,3}))?$/.exec(value);
 if(!match)return null;
 const base=BigInt(match[1]!)*1000n+BigInt((match[2]??'').padEnd(3,'0'));
 return base<=BigInt(Number.MAX_SAFE_INTEGER)?Number(base):null;
}

export function measurementInput(base:number,unit:MeasureUnit):string{
 if(unit==='base')return String(base);
 const value=BigInt(base),fraction=trimTrailingZeros(String(value%1000n).padStart(3,'0'));
 return String(value/1000n)+(fraction?'.'+fraction:'');
}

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
