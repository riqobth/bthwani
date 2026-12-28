import {trimTrailingZeros} from '../../validation/integer-input';

// Preserve every gram when displaying kilograms in parcel custody views.
export function formatParcelWeight(grams:number):string {
 if(grams<1000)return `${grams} جم`;
 const whole=Math.floor(grams/1000);
 const fraction=trimTrailingZeros(String(grams%1000).padStart(3,'0'));
 return `${whole}${fraction?'.'+fraction:''} كجم`;
}

// Accept Arabic and Persian digits and the decimal separator used by Arabic keyboards.
export function parseParcelWeightInput(raw:string):number|null|'invalid' {
 const normalized=raw.trim().replace(/[٠-٩]/g,d=>String(d.charCodeAt(0)-0x660))
  .replace(/[۰-۹]/g,d=>String(d.charCodeAt(0)-0x6f0)).replace(/[٫،,]/g,'.');
 if(!normalized)return null;
 if(!/^\d+(?:\.\d{1,3})?$/.test(normalized))return 'invalid';
 const [whole,fraction='']=normalized.split('.');
 const grams=Number(whole)*1000+Number(fraction.padEnd(3,'0'));
 return Number.isSafeInteger(grams)&&grams>=1&&grams<=500000?grams:'invalid';
}
