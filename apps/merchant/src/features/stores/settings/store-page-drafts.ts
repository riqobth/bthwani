import {File,Paths} from 'expo-file-system';
import {Platform} from 'react-native';
import type {StorePageChange} from '@bthwani/api-client';

export type PageDraft={baseRevision:number;arabic:string;english:string;pending?:StorePageChange};
const validText=(s:unknown):s is string=>typeof s==='string'&&[...s].length<=8000;
const requestId=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
function validDraft(value:unknown):value is PageDraft {
 if(!value||typeof value!=='object')return false;
 const d=value as PageDraft;
 if(!Number.isSafeInteger(d.baseRevision)||d.baseRevision<0||!validText(d.arabic)||!validText(d.english))return false;
 if(!d.pending)return true;
 const p=d.pending;
 return Number.isSafeInteger(p.expectedRevision)&&p.expectedRevision===d.baseRevision&&
  typeof p.requestId==='string'&&requestId.test(p.requestId)&&validText(p.arabic)&&validText(p.english)&&
  ((p.status==='published'&&!!p.arabic)||(p.status==='withdrawn'&&!p.arabic&&!p.english));
}

export function storePageDraftStorage(scope:string,id:number,kind:string) {
 if(!/^[a-f0-9]{64}$/.test(scope)||!Number.isSafeInteger(id)||id<1||
  !['about','returns','warranty','faq','privacy','terms'].includes(kind))throw new Error('Invalid draft scope');
 const name=`bthwani-store-page-v2-${scope}-${id}-${kind}`;
 const file=(key:string)=>new File(Paths.document,`${key}.json`);
 function read(key:string):string|null {
  if(Platform.OS==='web')return globalThis.localStorage.getItem(key);
  const f=file(key);return f.exists?f.textSync():null;
 }
 function write(key:string,raw:string) {
  if(Platform.OS==='web')globalThis.localStorage.setItem(key,raw);
  else file(key).writeSync(raw);
  if(read(key)!==raw)throw new Error('Draft was not saved');
 }
 function pendingKeys():string[] {
  const prefix=`${name}-request-`;
  if(Platform.OS==='web'){
   const storage=globalThis.localStorage;
   return Array.from({length:storage.length},(_,i)=>storage.key(i))
    .filter((key):key is string=>!!key&&key.startsWith(prefix)&&requestId.test(key.slice(prefix.length))).sort();
  }
  return Paths.document.list().flatMap(entry=>{
   if(!(entry instanceof File)||!entry.name.startsWith(prefix)||!entry.name.endsWith('.json'))return [];
   const key=entry.name.slice(0,-5);
   return requestId.test(key.slice(prefix.length))?[key]:[];
  }).sort();
 }
 function parse(raw:string):PageDraft {
  const draft:unknown=JSON.parse(raw);
  if(!validDraft(draft))throw new Error('Invalid stored draft');
  return draft;
 }
 return {
  read():PageDraft|null {
   // Each unresolved request has its own immutable slot. Another browser tab
   // can edit the draft without removing a request whose outcome is unknown.
   const pending=pendingKeys()[0];
   if(pending){
    const raw=read(pending);
    if(raw===null)throw new Error('Missing pending request');
    const d=parse(raw);
    if(!d.pending||pending!==`${name}-request-${d.pending.requestId}`)throw new Error('Invalid pending request');
    return d;
   }
   const raw=read(name);return raw===null?null:parse(raw);
  },
  write(draft:PageDraft) {
   if(!validDraft(draft))throw new Error('Invalid draft');
   const raw=JSON.stringify(draft);
   if(draft.pending){
    const key=`${name}-request-${draft.pending.requestId}`;
    const prior=read(key);
    if(prior!==null&&prior!==raw)throw new Error('Request identity already used');
    if(prior===null)write(key,raw);
   }else write(name,raw);
  },
  finish(original:PageDraft,next:PageDraft,request:string):PageDraft|null {
   if(!requestId.test(request)||!validDraft(next)||next.pending)throw new Error('Invalid request');
   const raw=read(name), saved=raw===null?null:parse(raw);
   // Preserve edits made in another tab while the request was in flight.
   if(!saved||(saved.baseRevision===original.baseRevision&&saved.arabic===original.arabic&&saved.english===original.english))
    write(name,JSON.stringify(next));
   const key=`${name}-request-${request}`;
   if(Platform.OS==='web')globalThis.localStorage.removeItem(key);
   else {const f=file(key);if(f.exists)f.delete()}
   return this.read();
  },
 };
}
