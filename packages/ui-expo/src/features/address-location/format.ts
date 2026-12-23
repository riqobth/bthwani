export function streetSuggestion(address: {
 street?:string|null;streetNumber?:string|null;district?:string|null;
}):string|null{
 const clean=(s:string|null|undefined)=>s?.trim()??'';
 const street=clean(address.street);
 if(!street)return null;
 const parts=[street,clean(address.streetNumber),clean(address.district)].filter(Boolean);
 const result=[...new Set(parts)].join('، ');
 return result.length<=240&&Array.from(result).every(char=>{
  const code=char.codePointAt(0)??0;
  return code>=32&&(code<127||code>159);
 })?result:null;
}

// Geocoders may omit the city. Compare only known names and leave the
// selected service area authoritative when names differ or are unavailable.
export function locationCityMismatch(expected:string|undefined,actual:string|null|undefined):boolean{
 const normalize=(value:string|null|undefined)=>(value??'').normalize('NFKC')
  .toLowerCase().replace(/[\p{M}\sـ]/gu,'');
 const selected=normalize(expected),located=normalize(actual);
 return !!selected&&!!located&&selected!==located;
}
