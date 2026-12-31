import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {DiscoveryCategory,DiscoveryCategoryCreate,DiscoveryCategoryUpdate,StoreCategoryAssignment,StoreReservationCategoryAssignment} from './contracts';
import {ServiceError} from '../../service-error';
import {isDiscoveryCategoryIcon} from './discovery-category-icons';
import {isNonNilUuid,record,storeId} from '../../validation/primitives';

const revision=(v:unknown):v is string=>typeof v==='string'&&/^[1-9][0-9]{0,17}$/.test(v);
const reservationAssignmentRevision=(v:unknown):v is string=>typeof v==='string'&&/^(0|[1-9][0-9]{0,15})$/.test(v)&&Number.isSafeInteger(Number(v));
const maxDiscoveryCategories=101;
function fields(v:unknown):v is Pick<DiscoveryCategory,'nameAr'|'destination'|'icon'|'sortOrder'|'active'|'parentId'>{
 return record(v)&&typeof v.nameAr==='string'&&v.nameAr.trim()===v.nameAr&&
  [...v.nameAr].length>=1&&[...v.nameAr].length<=80&&!/[\p{Cc}]/u.test(v.nameAr)&&
  (v.destination==='stores'||v.destination==='parcels'||v.destination==='rides'||v.destination==='shopping'||v.destination==='reservations')&&isDiscoveryCategoryIcon(v.icon)&&Number.isSafeInteger(v.sortOrder)&&Number(v.sortOrder)>=0&&
  Number(v.sortOrder)<=10000&&typeof v.active==='boolean'&&(v.parentId===null||storeId(v.parentId));
}
function category(v:unknown):DiscoveryCategory{
 if(!record(v)||!storeId(v.id)||!revision(v.revision)||!fields(v))throw new ServiceError(503);
 return v as DiscoveryCategory;
}
function page(v:unknown){
 if(!Array.isArray(v)||v.length>maxDiscoveryCategories)throw new ServiceError(503);
 const rows=v.map(category);
 if(new Set(rows.map(x=>x.id)).size!==rows.length||
  rows.some((x,i)=>{const prev=rows[i-1];return prev!==undefined&&(x.sortOrder<prev.sortOrder||(x.sortOrder===prev.sortOrder&&x.id<=prev.id));})||
  rows.some(x=>x.parentId!==null&&(!rows.some(p=>p.id===x.parentId&&p.destination==='reservations'&&p.parentId===null)||x.destination!=='reservations')))throw new ServiceError(503);
 return rows;
}
function same(a:DiscoveryCategory,b:Pick<DiscoveryCategory,'nameAr'|'destination'|'icon'|'sortOrder'|'active'|'parentId'>){
 return a.nameAr===b.nameAr&&a.destination===b.destination&&a.icon===b.icon&&a.sortOrder===b.sortOrder&&a.active===b.active&&a.parentId===b.parentId;
}
export function discoveryCategoryOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  publicDiscoveryCategories:()=>bounded(async signal=>{
   const r=await api.GET('/discovery-categories',{signal});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const rows=page(r.data);if(rows.some(x=>!x.active))throw new ServiceError(503);return rows;
  }),
  operatorDiscoveryCategories:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/discovery-categories',{signal,headers:headers(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);return page(r.data);
  }),
  createOperatorDiscoveryCategory:(s:Session,body:DiscoveryCategoryCreate)=>bounded(async signal=>{
   if(!fields(body)||!body.active||!isNonNilUuid(body.requestId))throw new ServiceError(400);
   const r=await api.POST('/operator/discovery-categories',{signal,headers:writeHeaders(s),body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const row=category(r.data);if(!same(row,body)||row.revision!=='1')throw new ServiceError(503);return row;
  }),
  updateOperatorDiscoveryCategory:(s:Session,id:number,body:DiscoveryCategoryUpdate)=>bounded(async signal=>{
   if(!storeId(id)||!fields(body)||!revision(body.revision))throw new ServiceError(400);
   const r=await api.PUT('/operator/discovery-categories/{id}',{signal,headers:writeHeaders(s),params:{path:{id}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const row=category(r.data);if(row.id!==id||!same(row,body))throw new ServiceError(503);return row;
  }),
  orderOperatorDiscoveryCategories:(s:Session,order:Pick<DiscoveryCategory,'id'|'revision'>[])=>bounded(async signal=>{
   if(order.length>maxDiscoveryCategories||new Set(order.map(x=>x.id)).size!==order.length||
    order.some(x=>!storeId(x.id)||!revision(x.revision)))throw new ServiceError(400);
   const r=await api.PUT('/operator/discovery-categories/order',{signal,headers:writeHeaders(s),body:{order}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const rows=page(r.data);
   if(rows.length!==order.length||rows.some((x,i)=>x.id!==order[i]?.id||x.sortOrder!==i*100))throw new ServiceError(503);
   return rows;
  }),
  operatorStoreCategoryAssignments:(s:Session,after=0)=>bounded(async signal=>{
   if(!Number.isSafeInteger(after)||after<0)throw new ServiceError(400);
   const r=await api.GET('/operator/store-category-assignments',{signal,headers:headers(s),params:{query:{after}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const data:unknown=r.data;
   if(!Array.isArray(data)||data.length>100)throw new ServiceError(503);
   let cursor=after;
   return data.map((v):StoreCategoryAssignment=>{
    if(!record(v)||!storeId(v.id)||v.id<=cursor||typeof v.name!=='string'||!revision(v.revision)||
     (v.categoryId!==null&&!storeId(v.categoryId)))throw new ServiceError(503);
    cursor=v.id;return v as StoreCategoryAssignment;
   });
  }),
  assignOperatorStoreCategory:(s:Session,id:number,categoryId:number,expected:string)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(categoryId)||!revision(expected))throw new ServiceError(400);
   const r=await api.PUT('/operator/stores/{id}/category',{signal,headers:writeHeaders(s),params:{path:{id}},
    body:{categoryId,revision:expected}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!r.data||!revision(r.data.revision))throw new ServiceError(503);return r.data.revision;
  }),
  operatorStoreReservationCategoryAssignments:(s:Session,after=0)=>bounded(async signal=>{
   if(!Number.isSafeInteger(after)||after<0)throw new ServiceError(400);
   const r=await api.GET('/operator/store-reservation-category-assignments',{signal,headers:headers(s),params:{query:{after}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const data:unknown=r.data;
   if(!Array.isArray(data)||data.length>100)throw new ServiceError(503);
   let cursor=after;
   return data.map((v):StoreReservationCategoryAssignment=>{
    if(!record(v)||!storeId(v.id)||v.id<=cursor||typeof v.name!=='string'||!['draft','submitted','published'].includes(String(v.stage))||
     (v.categoryId!==null&&!storeId(v.categoryId))||!reservationAssignmentRevision(v.revision))throw new ServiceError(503);
    cursor=v.id;return v as StoreReservationCategoryAssignment;
   });
  }),
  assignOperatorStoreReservationCategory:(s:Session,id:number,categoryId:number|null,expected:string)=>bounded(async signal=>{
   if(!storeId(id)||(categoryId!==null&&!storeId(categoryId))||!reservationAssignmentRevision(expected))throw new ServiceError(400);
   const r=await api.PUT('/operator/stores/{id}/reservation-category',{signal,headers:writeHeaders(s),params:{path:{id}},
    body:{categoryId,revision:expected}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!record(r.data)||r.data.categoryId!==categoryId||!reservationAssignmentRevision(r.data.revision)||Number(r.data.revision)<Number(expected))throw new ServiceError(503);
   return r.data.revision;
  }),
 };
}
