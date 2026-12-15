import type {CatalogItem,CreateCatalogItemInput,CreateSharedOfferInput} from '@bthwani/api-client';

// One unresolved catalogue write, retained only inside the current app
// process. The server receipt remains authoritative, never this memory.
type Scope={scope:string;storeId:number};
export type CatalogAttempt=Scope&(
 {kind:'private';input:CreateCatalogItemInput}|
 {kind:'shared';sourceItemId:number;input:CreateSharedOfferInput}
);
export function visibleCatalogAttempt(attempt:CatalogAttempt|null,scope:string|undefined,storeId:number|undefined):CatalogAttempt|null{
 return attempt&&scope&&attempt.scope===scope&&attempt.storeId===storeId?attempt:null;
}
export function canRestoreCatalogAttempt(attempt:CatalogAttempt,scope:string|undefined,stores:readonly {id:number}[]):boolean{
 return !!scope&&attempt.scope===scope&&stores.some(s=>s.id===attempt.storeId);
}
export function sameCatalogAttempt(a:CatalogAttempt,b:CatalogAttempt):boolean{
 if(a.scope!==b.scope||a.storeId!==b.storeId||a.kind!==b.kind)return false;
 if(a.input.requestId!==b.input.requestId||a.input.priceMinor!==b.input.priceMinor||
  a.input.currency!==b.input.currency||a.input.available!==b.input.available)return false;
 if(a.kind==='private'&&b.kind==='private')return a.input.title===b.input.title&&a.input.unit===b.input.unit&&a.input.stockQty===b.input.stockQty;
 return a.kind==='shared'&&b.kind==='shared'&&a.sourceItemId===b.sourceItemId&&a.input.sourceRevision===b.input.sourceRevision;
}

// A confirmed replay can already be present in the freshly reloaded list.
// Keep its position and avoid a redundant state update; never create a second row.
export function reconcileCreatedItem(rows:CatalogItem[]|null,created:CatalogItem):CatalogItem[]{
 if(!rows)return [created];
 const existing=rows.find(row=>row.id===created.id);
 if(!existing)return [...rows,created];
 if(existing.revision===created.revision&&existing.storeId===created.storeId&&existing.title===created.title&&
  existing.unit===created.unit&&existing.priceMinor===created.priceMinor&&existing.currency===created.currency&&
  existing.stockQty===created.stockQty&&existing.available===created.available)return rows;
 return rows.map(row=>row.id===created.id?created:row);
}
