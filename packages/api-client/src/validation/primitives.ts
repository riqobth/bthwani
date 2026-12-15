import { ServiceError } from '../service-error';

export function record(v:unknown):v is Record<string,unknown>{return typeof v==='object'&&v!==null}
// Generated types describe the wire contract, but cannot validate untrusted JSON.
export function storeId(v:unknown):v is number{return typeof v==='number'&&Number.isSafeInteger(v)&&v>=1}
// An explicitly provided atomic amount may be zero; identifiers may not.
export function nonnegativeMinor(v:unknown):v is number{return typeof v==='number'&&Number.isSafeInteger(v)&&v>=0}
export function validDraftText(value:string){
 return !/[\x00-\x1f\x7f-\x9f\uFFFD]/.test(value);
}
export function trimmedText(v:unknown,max:number,status:number){
 if(typeof v!=='string'||!v||/^\p{White_Space}|\p{White_Space}$/u.test(v)||Array.from(v).length>max||!validDraftText(v))throw new ServiceError(status);
 return v;
}
export function optionalTrimmedText(v:unknown,max:number,required:boolean,status:number){
 if(typeof v!=='string'||(required&&!v)||/^\p{White_Space}|\p{White_Space}$/u.test(v)||Array.from(v).length>max||!validDraftText(v))throw new ServiceError(status);
 return v;
}
const uuidPattern=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export function isNonNilUuid(value:unknown):value is string{
 return typeof value==='string'&&uuidPattern.test(value)&&value!=='00000000-0000-0000-0000-000000000000';
}
export function validToken(v:unknown):v is string{
 return typeof v==='string'&&v.length>0&&v.length<=4096&&!/[,\s\x00-\x1f\x7f]/.test(v);
}
// Credentials may travel over HTTP only to a canonical same-device loopback origin.
export function serviceOrigin(value:string):string{
 let u:URL;
 try{u=new URL(value)}catch{throw new ServiceError(400)}
 if((value!==u.origin&&value!==u.origin+'/')||!u.hostname||u.username||u.password||u.search||u.hash||
  (u.protocol!=='https:'&&(u.protocol!=='http:'||u.hostname!=='127.0.0.1'||!u.port||u.port==='0')))throw new ServiceError(400);
 return u.origin;
}
