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
