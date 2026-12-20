import type {CatalogItem} from '@bthwani/api-client';
import type {CatalogDocumentRow} from './catalog-document';

// Matching only suggests candidates. A title and unit cannot establish SKU identity.
function key(title:string,unit:string){
 const normalize=(value:string)=>value.normalize('NFKC').toLowerCase().trim().replace(/\s+/gu,' ');
 return JSON.stringify([normalize(title),normalize(unit)]);
}
export function catalogDocumentMatches(
 rows:readonly (CatalogDocumentRow&{line:number})[],items:readonly Pick<CatalogItem,'id'|'title'|'unit'>[]
){
 const offers=new Map<string,number[]>(),lines=new Map<string,number[]>();
 for(const item of items){
  const k=key(item.title,item.unit),group=offers.get(k)??[];group.push(item.id);offers.set(k,group);
 }
 for(const row of rows){
  const k=key(row.title,row.unit),group=lines.get(k)??[];group.push(row.line);lines.set(k,group);
 }
 return new Map(rows.map(row=>{
  const k=key(row.title,row.unit);
  return [row.line,{offerIds:offers.get(k)??[],otherLines:(lines.get(k)??[]).filter(line=>line!==row.line)}] as const;
 }));
}
