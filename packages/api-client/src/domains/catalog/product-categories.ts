import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {ProductCategory,ProductCategoryCreate,ProductCategoryUpdate,ProductCategorySuggestion,PublicProductCategory,ProductCategoryRequest,ProductCategoryRequestCreate,ProductCategoryRequestDecision} from './contracts';
import {isProductCategoryIcon,productCategoryTree} from './product-category-tree';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,record,storeId} from '../../validation/primitives';

const revision=(v:unknown):v is string=>typeof v==='string'&&/^[1-9][0-9]{0,17}$/.test(v);
const text=(v:unknown,max:number,min=0):v is string=>typeof v==='string'&&v.trim()===v&&
 Array.from(v).length>=min&&Array.from(v).length<=max&&!/[\p{Cc}]/u.test(v);
type CategoryFields=Pick<ProductCategory,'nameAr'|'nameEn'|'aliases'|'active'|'parentId'|'sortOrder'|'icon'>;
function validFields(v:unknown):v is CategoryFields{
 return record(v)&&text(v.nameAr,120,1)&&text(v.nameEn,120)&&typeof v.active==='boolean'&&(v.parentId===null||storeId(v.parentId))&&
  Number.isSafeInteger(v.sortOrder)&&Number(v.sortOrder)>=0&&Number(v.sortOrder)<=10000&&isProductCategoryIcon(v.icon)&&
  Array.isArray(v.aliases)&&v.aliases.length<=8&&v.aliases.every(x=>text(x,80,3));
}
function category(v:unknown):ProductCategory{
 if(!record(v)||!storeId(v.id)||!revision(v.revision)||!validFields(v))throw new ServiceError(503);
 return v as ProductCategory;
}
function same(a:CategoryFields,b:CategoryFields){
 return a.nameAr===b.nameAr&&a.nameEn===b.nameEn&&a.active===b.active&&a.parentId===b.parentId&&a.sortOrder===b.sortOrder&&a.icon===b.icon&&
  a.aliases.length===b.aliases.length&&a.aliases.every((x,i)=>x===b.aliases[i]);
}
function publicCategory(v:unknown):PublicProductCategory{
 if(!record(v)||!storeId(v.id)||!text(v.nameAr,120,1)||!text(v.nameEn,120)||
  !Array.isArray(v.aliases)||v.aliases.length>8||!v.aliases.every(x=>text(x,80,3))||
  (v.parentId!==null&&!storeId(v.parentId))||!Number.isSafeInteger(v.sortOrder)||
  Number(v.sortOrder)<0||Number(v.sortOrder)>10000||!isProductCategoryIcon(v.icon))throw new ServiceError(503);
 return v as PublicProductCategory;
}
function requestRow(v:unknown):ProductCategoryRequest{
 if(!record(v)||!storeId(v.id)||!storeId(v.storeId)||!isNonNilUuid(v.requestId)||!text(v.nameAr,120,1)||
  (v.parentId!==null&&!storeId(v.parentId))||(v.categoryId!==null&&!storeId(v.categoryId))||
  !['pending','approved','rejected'].includes(String(v.state))||!revision(v.revision)||!text(v.note,500)||
  ((v.state==='approved')!==(v.categoryId!==null)))throw new ServiceError(503);
 return v as ProductCategoryRequest;
}
function requestPage(v:unknown,after:number){
 if(!Array.isArray(v)||v.length>100)throw new ServiceError(503);
 const rows=v.map(requestRow);let cursor=after;
 for(const row of rows){if(row.id<=cursor)throw new ServiceError(503);cursor=row.id}return rows;
}
export function productCategoryOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  storeProductCategoryRequests:(s:Session,id:number,after=0)=>bounded(async signal=>{
   if(!storeId(id)||!Number.isSafeInteger(after)||after<0)throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/product-category-requests',{signal,headers:headers(s),params:{path:{id},query:{after}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const rows=requestPage(r.data,after);if(rows.some(x=>x.storeId!==id))throw new ServiceError(503);return rows;
  }),
  submitStoreProductCategoryRequest:(s:Session,id:number,body:ProductCategoryRequestCreate)=>bounded(async signal=>{
   if(!storeId(id)||!isNonNilUuid(body.requestId)||!text(body.nameAr,120,1)||(body.parentId!==null&&!storeId(body.parentId)))throw new ServiceError(400);
   const r=await api.POST('/stores/{id}/product-category-requests',{signal,headers:writeHeaders(s),params:{path:{id}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const row=requestRow(r.data);
   if(row.storeId!==id||row.requestId!==body.requestId||row.nameAr!==body.nameAr||row.parentId!==body.parentId)throw new ServiceError(503);
   return row;
  }),
  operatorProductCategoryRequests:(s:Session,after=0)=>bounded(async signal=>{
   if(!Number.isSafeInteger(after)||after<0)throw new ServiceError(400);
   const r=await api.GET('/operator/product-category-requests',{signal,headers:headers(s),params:{query:{after}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return requestPage(r.data,after);
  }),
  resolveOperatorProductCategoryRequest:(s:Session,id:number,body:ProductCategoryRequestDecision)=>bounded(async signal=>{
   if(!storeId(id)||!revision(body.revision)||(body.categoryId!==null&&!storeId(body.categoryId))||
    !['approve','reject'].includes(body.decision)||!text(body.note,500)||(body.decision==='reject'&&(body.categoryId!==null||!body.note)))throw new ServiceError(400);
   const r=await api.POST('/operator/product-category-requests/{id}/decision',{signal,headers:writeHeaders(s),params:{path:{id}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);const row=requestRow(r.data);
   if(row.id!==id||row.state!==(body.decision==='approve'?'approved':'rejected'))throw new ServiceError(503);return row;
  }),
  publicProductCategories:()=>bounded(async signal=>{
   const rows:PublicProductCategory[]=[];let after=0;
   while(rows.length<1000){
    const r=await api.GET('/catalogue/categories',{signal,params:{query:{after}}});
    if(!r.response.ok)throw new ServiceError(r.response.status);
    if(!Array.isArray(r.data)||r.data.length>100)throw new ServiceError(503);
    for(const item of r.data){
     const row=publicCategory(item);
     if(row.id<=after)throw new ServiceError(503);
     rows.push(row);after=row.id;
    }
    if(r.data.length<100)break;
   }
   if(productCategoryTree(rows).length!==rows.length)throw new ServiceError(503);
   return rows;
  }),
  operatorProductCategories:(s:Session,after=0)=>bounded(async signal=>{
   if(!Number.isSafeInteger(after)||after<0)throw new ServiceError(400);
   const r=await api.GET('/operator/catalogue/categories',{signal,headers:headers(s),params:{query:{after}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!Array.isArray(r.data)||r.data.length>100)throw new ServiceError(503);
   const rows=r.data.map(category);let cursor=after;
   for(const row of rows){if(row.id<=cursor)throw new ServiceError(503);cursor=row.id}
   return rows;
  }),
  createOperatorProductCategory:(s:Session,body:ProductCategoryCreate)=>bounded(async signal=>{
   if(!validFields(body)||!body.active||!isNonNilUuid(body.requestId))throw new ServiceError(400);
   const r=await api.POST('/operator/catalogue/categories',{signal,headers:writeHeaders(s),body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const row=category(r.data);if(!same(row,body)||row.revision!=='1')throw new ServiceError(503);return row;
  }),
  updateOperatorProductCategory:(s:Session,id:number,body:ProductCategoryUpdate)=>bounded(async signal=>{
   if(!storeId(id)||!revision(body.revision)||!validFields(body))throw new ServiceError(400);
   const r=await api.PUT('/operator/catalogue/categories/{id}',{signal,headers:writeHeaders(s),params:{path:{id}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const row=category(r.data);if(row.id!==id||!same(row,body))throw new ServiceError(503);return row;
  }),
  assignOperatorProductCategory:(s:Session,id:number,expected:string,categoryId:number|null)=>bounded(async signal=>{
   if(!storeId(id)||!revision(expected)||(categoryId!==null&&!storeId(categoryId)))throw new ServiceError(400);
   const r=await api.PUT('/operator/catalogue/products/{id}/category',{signal,headers:writeHeaders(s),params:{path:{id}},body:{revision:expected,categoryId}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!r.data||!revision(r.data.revision))throw new ServiceError(503);
   return r.data.revision;
  }),
  suggestStoreProductCategories:(s:Session,id:number,titles:string[])=>bounded(async signal=>{
   if(!storeId(id)||titles.length<1||titles.length>100||!titles.every(t=>text(t,120,1)))throw new ServiceError(400);
   const r=await api.POST('/stores/{id}/catalogue-categories/suggest',{signal,headers:writeHeaders(s),params:{path:{id}},body:{titles}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!Array.isArray(r.data)||r.data.length!==titles.length)throw new ServiceError(503);
   return r.data.map((items):ProductCategorySuggestion[]=>{
    if(!Array.isArray(items)||items.length>3)throw new ServiceError(503);
    const ids=new Set<number>();
    for(const item of items){
     if(!record(item)||!storeId(item.id)||ids.has(item.id)||!text(item.nameAr,120,1)||!text(item.nameEn,120))throw new ServiceError(503);
     ids.add(item.id);
    }
    return items;
   });
  }),
 };
}
