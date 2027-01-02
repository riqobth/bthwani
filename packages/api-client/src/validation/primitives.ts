import { ServiceError } from '../service-error';

export function record(v:unknown):v is Record<string,unknown>{return typeof v==='object'&&v!==null}
// Generated types describe the wire contract, but cannot validate untrusted JSON.
export function storeId(v:unknown):v is number{return typeof v==='number'&&Number.isSafeInteger(v)&&v>=1}
// An explicitly provided atomic amount may be zero; identifiers may not.
export function nonnegativeMinor(v:unknown):v is number{return typeof v==='number'&&Number.isSafeInteger(v)&&v>=0}
export function validCurrencyCode(value:unknown):value is string{
 return typeof value==='string'&&/^(?:[A-Z]{3}|YER-SANAA|YER-ADEN)$/.test(value);
}
// A wire price is either unquoted or an intact, precisely representable amount/currency pair.
export function validOptionalPrice(amount:unknown,currency:unknown):boolean{
 if((amount===undefined||amount===null)&&(currency===undefined||currency===null))return true;
 return nonnegativeMinor(amount)&&validCurrencyCode(currency);
}
export function validDraftText(value:string){
 // biome-ignore lint/suspicious/noControlCharactersInRegex: Drafts must reject C0 and C1 controls.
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
export function isIsoDate(value:unknown):value is string{
 if(typeof value!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(value)||value<'1900-01-01'||value>'2090-12-31')return false;
 const d=new Date(`${value}T00:00:00Z`);
 return Number.isFinite(d.getTime())&&d.toISOString().slice(0,10)===value;
}
export function isTimestamp(value:unknown):value is string{
 return typeof value==='string'&&Number.isFinite(Date.parse(value));
}
export function validToken(v:unknown):v is string{
 // biome-ignore lint/suspicious/noControlCharactersInRegex: Tokens must reject ASCII controls.
 return typeof v==='string'&&v.length>0&&v.length<=4096&&!/[,\s\x00-\x1f\x7f]/.test(v);
}
// Credentials may travel over HTTP only to a canonical same-device loopback origin.
const localSubdomainPattern=/^[a-z][a-z0-9-]{0,31}\.localhost$/;
export function serviceOrigin(value:string):string{
 let u:URL;
 try{u=new URL(value)}catch{throw new ServiceError(400)}
 const localHttp=u.protocol==='http:'&&(u.hostname==='127.0.0.1'||localSubdomainPattern.test(u.hostname))&&!!u.port&&u.port!=='0';
 if((value!==u.origin&&value!==u.origin+'/')||!u.hostname||u.username||u.password||u.search||u.hash||
  (u.protocol!=='https:'&&!localHttp))throw new ServiceError(400);
 return u.origin;
}
