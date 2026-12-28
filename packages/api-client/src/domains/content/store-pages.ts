import type {components} from '../../generated/api.generated';
import type {ClientContext} from '../../client-context';
import {ServiceError} from '../../service-error';
import {storeId} from '../../validation/primitives';
import type {Session} from '../identity/contracts';

export type StorePage = components['schemas']['StorePage'];
export type StorePageKind = components['schemas']['StorePageKind'];
export type StorePolicyRevisions = components['schemas']['StorePolicyRevisions'];
export type StorePageChange = components['schemas']['StorePageChange'];
export const storePageKinds: readonly StorePageKind[] = ['about','returns','warranty','faq','privacy','terms'];
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const text = (s: unknown): s is string => typeof s==='string' && s===s.trim() &&
  [...s].length<=8000 && [...s].every(c=>{const n=c.codePointAt(0)??0;return n===10||n>=32&&n<127||n>159&&n!==65533});
const kindValid=(k: unknown): k is StorePageKind => storePageKinds.includes(k as StorePageKind);

function page(value: unknown,id:number): StorePage {
  if(!value||typeof value!=='object')throw new ServiceError(503);
  const p=value as StorePage;
  if(p.storeId!==id||!storeId(p.revision)||!kindValid(p.kind)||!text(p.arabic)||!text(p.english)||
    typeof p.effectiveAt!=='string'||!Number.isFinite(Date.parse(p.effectiveAt))||
    !((p.status==='published'&&p.arabic.length>0)||(p.status==='withdrawn'&&!p.arabic&&!p.english)))
    throw new ServiceError(503);
  return p;
}

function pages(value:unknown,id:number,publicOnly:boolean,kind?:StorePageKind,before?:number):StorePage[] {
  if(!Array.isArray(value)||value.length>(kind?50:6))throw new ServiceError(503);
  const rows=value.map(p=>page(p,id));
  if(rows.some((p,i)=>publicOnly&&p.status!=='published'||kind!==undefined&&
    (p.kind!==kind||(i>0&&p.revision>=(rows[i-1]?.revision??0))||(before!==undefined&&p.revision>=before)))||
    (!kind&&new Set(rows.map(p=>p.kind)).size!==rows.length))throw new ServiceError(503);
  return rows;
}

export function storePolicyRevisions(pages:readonly StorePage[]):StorePolicyRevisions {
  const result:StorePolicyRevisions={returns:0,warranty:0,privacy:0,terms:0};
  for(const p of pages){
    if(p.status!=='published'||p.kind==='about'||p.kind==='faq')continue;
    result[p.kind]=p.revision;
  }
  return result;
}

export function parseStorePolicies(value:unknown,id:number):StorePage[] {
  const result=pages(value,id,true);
  if(result.length>4||result.some(p=>p.kind==='about'||p.kind==='faq'))throw new ServiceError(503);
  return result;
}

export function parseStorePolicyRevisions(value:unknown,status=503):StorePolicyRevisions {
  if(!value||typeof value!=='object'||Array.isArray(value)||Object.keys(value).length!==4)throw new ServiceError(status);
  const v=value as Record<string,unknown>;
  for(const key of ['returns','warranty','privacy','terms']){
    const n=v[key];
    if(typeof n!=='number'||!Number.isSafeInteger(n)||n<0)throw new ServiceError(status);
  }
  return {returns:v.returns as number,warranty:v.warranty as number,privacy:v.privacy as number,terms:v.terms as number};
}

export function storePageOperations({api,headers,writeHeaders,bounded}:ClientContext) {
  function check(id:number,kind?:StorePageKind) {
    if(!storeId(id)||(kind!==undefined&&!kindValid(kind)))throw new ServiceError(400);
  }
  return {
    publicStorePages:(id:number)=>bounded(async signal=>{
      check(id);
      const r=await api.GET('/content/stores/{id}/pages',{signal,params:{path:{id}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return pages(r.data,id,true);
    }),
    ownedStorePages:(session:Session,id:number)=>bounded(async signal=>{
      check(id);
      const r=await api.GET('/stores/{id}/content/pages',{signal,headers:headers(session),params:{path:{id}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return pages(r.data,id,false);
    }),
    ownedStorePageHistory:(session:Session,id:number,kind:StorePageKind,beforeRevision?:number)=>bounded(async signal=>{
      check(id,kind);
      if(beforeRevision!==undefined&&!storeId(beforeRevision))throw new ServiceError(400);
      const r=await api.GET('/stores/{id}/content/pages/{kind}/history',{signal,headers:headers(session),
        params:{path:{id,kind},query:{beforeRevision}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return pages(r.data,id,false,kind,beforeRevision);
    }),
    changeOwnedStorePage:(session:Session,id:number,kind:StorePageKind,body:StorePageChange)=>bounded(async signal=>{
      check(id,kind);
      if(!Number.isSafeInteger(body.expectedRevision)||body.expectedRevision<0||body.expectedRevision>=Number.MAX_SAFE_INTEGER||
        !uuid.test(body.requestId)||body.requestId==='00000000-0000-0000-0000-000000000000'||
        !text(body.arabic)||!text(body.english)||
        !((body.status==='published'&&!!body.arabic)||(body.status==='withdrawn'&&!body.arabic&&!body.english)))
        throw new ServiceError(400);
      const r=await api.PUT('/stores/{id}/content/pages/{kind}',{signal,headers:writeHeaders(session),
        params:{path:{id,kind}},body});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const p=page(r.data,id);
      if(p.kind!==kind||p.revision!==body.expectedRevision+1||p.status!==body.status||
        p.arabic!==body.arabic||p.english!==body.english)throw new ServiceError(503);
      return p;
    }),
  };
}
