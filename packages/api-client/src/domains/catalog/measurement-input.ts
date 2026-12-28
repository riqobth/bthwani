import { normalizeDecimalDigits, parseIntegerInput, trimTrailingZeros } from '../../validation/integer-input';

export type MeasureUnit='base'|'standard';

// The standard unit is exactly 1,000 base units. Never round a draft.
export function measurementBase(raw:string,unit:MeasureUnit):number|null{
 if(unit==='base')return parseIntegerInput(raw,0,Number.MAX_SAFE_INTEGER);
 const value=normalizeDecimalDigits(raw.trim());
 const match=/^([0-9]{1,16})(?:[.٫]([0-9]{1,3}))?$/.exec(value);
 if(!match||match[1]===undefined)return null;
 const base=BigInt(match[1])*1000n+BigInt((match[2]??'').padEnd(3,'0'));
 return base<=BigInt(Number.MAX_SAFE_INTEGER)?Number(base):null;
}

export function measurementInput(base:number,unit:MeasureUnit):string{
 if(!Number.isSafeInteger(base)||base<0)return '';
 if(unit==='base')return String(base);
 const value=BigInt(base),fraction=trimTrailingZeros(String(value%1000n).padStart(3,'0'));
 return String(value/1000n)+(fraction?'.'+fraction:'');
}
