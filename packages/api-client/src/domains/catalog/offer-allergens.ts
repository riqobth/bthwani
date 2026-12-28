import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,record,storeId,trimmedText} from '../../validation/primitives';
import type {Offer} from './contracts';
import {parseOffer} from './catalog-validation';
import {parseVariableOffer,type VariableOffer} from './measured-quantity';

export type AllergenDeclaration={contains:string[];mayContain:string[]};
export type OfferAllergenReceipt={storeId:number;itemId:number;identityVersion:string;revision:number;declaration:AllergenDeclaration|null};
export type OfferAllergenIdentity={productId:number;variantId:number;title:string;label:string;unit:string};
export type OfferAllergenState=OfferAllergenReceipt&{identity:OfferAllergenIdentity;stale:boolean};
export type SaveOfferAllergensInput={requestId:string;expectedRevision:number;identityVersion:string;declaration:AllergenDeclaration|null};
export type PublicOfferAllergenDetail=
 |{kind:'fixed';offer:Offer;declaration:AllergenDeclaration|null}
 |{kind:'measured';offer:VariableOffer;declaration:AllergenDeclaration|null};

export function validAllergenVersion(value:unknown):value is string{
 return typeof value==='string'&&/^[a-f0-9]{64}$/.test(value);
}
export function validAllergenDeclaration(value:unknown):value is AllergenDeclaration|null{
 if(value===null)return true;
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==2||
  !Array.isArray(value.contains)||!Array.isArray(value.mayContain))return false;
 const names=[...value.contains,...value.mayContain];
 if(names.length<1||names.length>20)return false;
 const seen=new Set<string>();
 for(const name of names){
  try{trimmedText(name,80,400)}catch{return false}
  const key=(name as string).toLowerCase();
  if(seen.has(key))return false;
  seen.add(key);
 }
 return true;
}
function revision(value:unknown):value is number{
 return typeof value==='number'&&Number.isSafeInteger(value)&&value>=0;
}
function sameDeclaration(a:AllergenDeclaration|null,b:AllergenDeclaration|null){
 return a===null||b===null?a===b:
  JSON.stringify(a.contains)===JSON.stringify(b.contains)&&JSON.stringify(a.mayContain)===JSON.stringify(b.mayContain);
}
function receipt(value:unknown,store:number,item:number):OfferAllergenReceipt{
 if(!record(value)||value.storeId!==store||value.itemId!==item||!validAllergenVersion(value.identityVersion)||
  !revision(value.revision)||!validAllergenDeclaration(value.declaration))throw new ServiceError(503);
 return {storeId:store,itemId:item,identityVersion:value.identityVersion,revision:value.revision,declaration:value.declaration};
}
export function validSaveOfferAllergensInput(value:unknown):value is SaveOfferAllergensInput{
 return record(value)&&!Array.isArray(value)&&Object.keys(value).length===4&&
  isNonNilUuid(value.requestId)&&value.requestId===value.requestId.toLowerCase()&&revision(value.expectedRevision)&&
  value.expectedRevision<Number.MAX_SAFE_INTEGER&&validAllergenVersion(value.identityVersion)&&validAllergenDeclaration(value.declaration);
}
export function offerAllergenOperations({api,contexts,headers,bounded}:ClientContext){
 const validIds=(store:number,item:number)=>storeId(store)&&storeId(item);
 return {
  ownerOfferAllergens:(s:Session,store:number,item:number)=>bounded(async signal=>{
   if(!contexts.has(s)||!validIds(store,item))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/items/{itemId}/allergens',{signal,cache:'no-store',headers:headers(s),params:{path:{id:store,itemId:item}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||Object.keys(v).length!==7||typeof v.stale!=='boolean')throw new ServiceError(503);
   const i=v.identity;
   if(!record(i)||Object.keys(i).length!==5||!storeId(i.productId)||!storeId(i.variantId))throw new ServiceError(503);
   const identity={productId:i.productId,variantId:i.variantId,title:trimmedText(i.title,120,503),
    label:trimmedText(i.label,120,503),unit:trimmedText(i.unit,40,503)};
   const parsed=receipt(v,store,item);
   if((parsed.revision===0&&(parsed.declaration!==null||v.stale))||(v.stale&&parsed.declaration===null))throw new ServiceError(503);
   return {...parsed,identity,stale:v.stale};
  }),
  saveOfferAllergens:(s:Session,store:number,item:number,input:SaveOfferAllergensInput)=>bounded(async signal=>{
   if(!contexts.has(s)||!validIds(store,item)||!validSaveOfferAllergensInput(input))throw new ServiceError(400);
   const r=await api.PUT('/stores/{id}/items/{itemId}/allergens',{signal,headers:headers(s),params:{path:{id:store,itemId:item}},body:input});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!record(r.data)||Object.keys(r.data).length!==5)throw new ServiceError(503);
   const parsed=receipt(r.data,store,item);
   if(parsed.revision!==input.expectedRevision+1||parsed.identityVersion!==input.identityVersion||
    !sameDeclaration(parsed.declaration,input.declaration))throw new ServiceError(503);
   return parsed;
  }),
  publicOfferAllergens:(store:number,item:number)=>bounded(async signal=>{
   if(!validIds(store,item))throw new ServiceError(400);
   const r=await api.GET('/public/stores/{id}/items/{itemId}/allergens',{signal,cache:'no-store',params:{path:{id:store,itemId:item}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||Object.keys(v).length!==3||!validAllergenDeclaration(v.declaration))throw new ServiceError(503);
   if(v.kind==='fixed'){
    const offer=parseOffer(v.offer);
    if(offer.storeId!==store||offer.id!==item)throw new ServiceError(503);
    return {kind:'fixed',offer,declaration:v.declaration} as const;
   }
   if(v.kind==='measured')return {kind:'measured',offer:parseVariableOffer(v.offer,store),declaration:v.declaration} as const;
   throw new ServiceError(503);
  }).then(result=>{
   if(result.kind==='measured'&&result.offer.itemId!==item)throw new ServiceError(503);
   return result;
  }),
 };
}
