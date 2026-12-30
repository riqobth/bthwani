import { draftQuantity,type CartDrafts,type DraftLine,type StoreCarts } from './cart';

const limit=16_384;
const quantityText=/^[0-9٠-٩۰-۹]{1,8}$/;
const checkpointOwner=/^[a-f0-9]{64}$/;
type StoredLine=[number,number,string,string,string,number,string,string?];
type Slot={read:()=>string|null;write:(value:string)=>void};
type SaveResult='saved'|'memory'|'blocked';
const safeId=(n:number)=>Number.isSafeInteger(n)&&n>0;

export function cartCheckpoint(drafts:CartDrafts,partition:string):string|null{
 if(!drafts.owner||!checkpointOwner.test(drafts.owner))return '';
 const lines:StoredLine[]=[];
 for(const [store,cart] of Object.entries(drafts.stores)){
  for(const {itemId,raw,expected} of Object.values(cart)){
   const quantity=draftQuantity({itemId,raw,expected});
   const text=quantity===null||quantity===0?'':quantityText.test(raw)?raw:String(quantity);
   const line:StoredLine=[Number(store),itemId,text,expected.title,expected.unit,expected.priceMinor,expected.currency];
   if(expected.catalogIdentityVersion)line.push(expected.catalogIdentityVersion);
   lines.push(line);
   if(lines.length>400)return null;
  }
 }
 if(!lines.length)return '';
 const value=JSON.stringify({version:1,partition,owner:drafts.owner,lines});
 return value.length<=limit?value:null;
}

export function restoreCartCheckpoint(value:string|null,owner:string,partition:string):StoreCarts|null{
 if(!value||value.length>limit||!checkpointOwner.test(owner))return null;
 try{
  const data:unknown=JSON.parse(value);
  if(!data||typeof data!=='object'||!('version' in data)||data.version!==1||
   !('owner' in data)||data.owner!==owner||!('partition' in data)||data.partition!==partition||
   !('lines' in data)||!Array.isArray(data.lines)||data.lines.length>400)return null;
  const stores:StoreCarts={};
  for(const line of data.lines){
   if(!Array.isArray(line)||(line.length!==7&&line.length!==8))return null;
   const [store,itemId,raw,title,unit,priceMinor,currency,catalogIdentityVersion]=line as StoredLine;
   if(line.length===8&&(typeof catalogIdentityVersion!=='string'||catalogIdentityVersion.length!==64||!checkpointOwner.test(catalogIdentityVersion)))return null;
   if(!safeId(store)||!safeId(itemId)||!(raw===''||(typeof raw==='string'&&quantityText.test(raw)))||
    typeof title!=='string'||!title.trim()||Array.from(title).length>120||
    typeof unit!=='string'||!unit.trim()||Array.from(unit).length>40||
    !Number.isSafeInteger(priceMinor)||priceMinor<0||typeof currency!=='string'||!/^[A-Z]{3}$/.test(currency))return null;
   const cart=stores[store]??{};
   stores[store]=cart;
   if(cart[itemId])return null;
   const restored:DraftLine={itemId,raw,expected:{title,unit,priceMinor,currency,...(catalogIdentityVersion?{catalogIdentityVersion}:{})}};
   if(raw&&!(Number(draftQuantity(restored))>=1))return null;
   cart[itemId]=restored;
  }
  return stores;
 }catch{return null}
}

// A memory-only basket is safe only when an older snapshot cannot reappear
// after the durable checkout attempt has been retired.
export function saveCartCheckpoint(slot:Slot,drafts:CartDrafts,partition:string):SaveResult{
 try{
  const value=cartCheckpoint(drafts,partition);
  if(value!==null){slot.write(value);return 'saved'}
 }catch{}
 try {slot.write('');return 'memory'}catch{return 'blocked'}
}
