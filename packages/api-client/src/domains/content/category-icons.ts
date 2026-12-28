import type {ClientContext} from '../../client-context';
import type {CategoryIconAsset,CategoryIconUpload} from './contracts';
import type {Session} from '../identity/contracts';
import {ServiceError} from '../../service-error';
import {record} from '../../validation/primitives';

const digest=(v:unknown):v is string=>typeof v==='string'&&v.length===64&&/^[0-9a-f]{64}$/.test(v);
const text=(v:unknown,max:number):v is string=>typeof v==='string'&&v.trim()===v&&
 Array.from(v).length>=1&&Array.from(v).length<=max&&!/[\p{Cc}]/u.test(v);
function asset(v:unknown):CategoryIconAsset{
 if(!record(v)||!digest(v.digest)||!text(v.label,80)||!text(v.rightsReference,240))throw new ServiceError(503);
 return v as CategoryIconAsset;
}
export function categoryIconOperations({api,apiUrl,headers,writeHeaders,bounded}:ClientContext){
 function uri(value:string,operator:boolean){
  if(!digest(value))throw new ServiceError(400);
  return `${apiUrl}/${operator?'operator/':''}category-icons/${value}/image`;
 }
 return {
  categoryIconImageUri:(value:string)=>uri(value,false),
  operatorCategoryIconImageUri:(value:string)=>uri(value,true),
  operatorCategoryIcons:(session:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/category-icons',{signal,headers:headers(session)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!Array.isArray(r.data)||r.data.length>1000)throw new ServiceError(503);
   const rows=r.data.map(asset);
   if(new Set(rows.map(x=>x.digest)).size!==rows.length)throw new ServiceError(503);
   return rows;
  }),
  uploadOperatorCategoryIcon:(session:Session,body:CategoryIconUpload)=>bounded(async signal=>{
   if(!text(body.label,80)||!text(body.rightsReference,240)||body.rightsConfirmed!==true||
    typeof body.base64!=='string'||body.base64.length<1||body.base64.length>699052||
    body.base64.length%4!==0||!/^[A-Za-z0-9+/]*={0,2}$/.test(body.base64))throw new ServiceError(400);
   const r=await api.POST('/operator/category-icons',{signal,headers:writeHeaders(session),body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=asset(r.data);
   if(result.label!==body.label||result.rightsReference!==body.rightsReference)throw new ServiceError(503);
   return result;
  }),
 };
}
