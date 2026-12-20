import type {CreateSharedOfferInput} from '@bthwani/api-client';

// One unresolved catalogue write, retained only inside the current app
// process. The server receipt remains authoritative, never this memory.
type Scope={scope:string;storeId:number};
export type CatalogAttempt=Scope&{kind:'shared';sourceItemId:number;input:CreateSharedOfferInput};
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
 return a.sourceItemId===b.sourceItemId&&a.input.sourceRevision===b.input.sourceRevision;
}
