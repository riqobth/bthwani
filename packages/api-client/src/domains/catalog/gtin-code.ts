// GTIN-8, UPC-A, EAN-13 and GTIN-14 share a check digit after left padding.
export function normalizeGTIN(raw:string):string|null {
 const value=raw.trim();
 if(!/^(?:[0-9]{8}|[0-9]{12}|[0-9]{13}|[0-9]{14})$/.test(value))return null;
 const code=value.padStart(14,'0');
 if(/^0+$/.test(code))return null;
 let sum=0;
 for(let i=0;i<14;i++)sum+=Number(code[i])*(i%2===0?3:1);
 return sum%10===0?code:null;
}
