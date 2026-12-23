import type {ClientContext} from '../client-context';
import type {Session,ProductCategory,ProductCategoryCreate,ProductCategoryUpdate,ProductCategorySuggestion} from '../contracts';
import {ServiceError} from '../service-error';
import {isNonNilUuid,record,storeId} from '../validation/primitives';

const revision=(v:unknown):v is string=>typeof v==='string'&&/^[1-9][0-9]{0,17}$/.test(v);
const text=(v:unknown,max:number,min=0):v is string=>typeof v==='string'&&v.trim()===v&&
 Array.from(v).length>=min&&Array.from(v).length<=max&&!/[\p{Cc}]/u.test(v);
function validFields(v:unknown):v is Pick<ProductCategory,'nameAr'|'nameEn'|'aliases'|'active'>{
 return record(v)&&text(v.nameAr,120,1)&&text(v.nameEn,120)&&typeof v.active==='boolean'&&
  Array.isArray(v.aliases)&&v.aliases.length<=8&&v.aliases.every(x=>text(x,80,3));
}
function category(v:unknown):ProductCategory{
 if(!record(v)||!storeId(v.id)||!revision(v.revision)||!validFields(v))throw new ServiceError(503);
 return v as ProductCategory;
}
function same(a:Pick<ProductCategory,'nameAr'|'nameEn'|'aliases'|'active'>,b:Pick<ProductCategory,'nameAr'|'nameEn'|'aliases'|'active'>){
 return a.nameAr===b.nameAr&&a.nameEn===b.nameEn&&a.active===b.active&&
  a.aliases.length===b.aliases.length&&a.aliases.every((x,i)=>x===b.aliases[i]);
}
export function productCategoryOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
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
