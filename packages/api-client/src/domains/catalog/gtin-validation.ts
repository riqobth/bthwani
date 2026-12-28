import {normalizeDecimalDigits} from '../../validation/integer-input';

// Canonical GTIN-14 retains leading zeroes and validates the check digit.
export function canonicalGtin(raw:string):string|null {
 const digits=normalizeDecimalDigits(raw.trim());
 if(!/^(?:[0-9]{8}|[0-9]{12}|[0-9]{13}|[0-9]{14})$/.test(digits))return null;
 const code=digits.padStart(14,'0');
 if(code==='00000000000000')return null;
 const sum=[...code].reduce((total,digit,index)=>total+Number(digit)*(index%2===0?3:1),0);
 return sum%10===0?code:null;
}
