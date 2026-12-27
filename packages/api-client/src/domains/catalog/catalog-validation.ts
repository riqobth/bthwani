import {isProductCategoryIcon} from './product-category-tree';
import { ServiceError } from '../../service-error';
import type {CatalogItem,UpdateCatalogItemInput,Offer} from './contracts';
import { record,storeId,nonnegativeMinor,trimmedText,optionalTrimmedText,isNonNilUuid } from '../../validation/primitives';

export function parseOffer(value:unknown):Offer{
 if(!record(value)||!storeId(value.id)||!storeId(value.storeId)||
  !nonnegativeMinor(value.priceMinor)||typeof value.currency!=='string'||!/^[A-Z]{3}$/.test(value.currency)||
  !storeId(value.stockQty)||value.stockQty>2147483647)throw new ServiceError(503);
 const base={id:value.id,storeId:value.storeId,title:trimmedText(value.title,120,503),
  unit:trimmedText(value.unit,40,503),priceMinor:value.priceMinor,currency:value.currency,stockQty:value.stockQty};
 const hasOptions=Object.hasOwn(value,'hasOptions');
 if(hasOptions&&typeof value.hasOptions!=='boolean')throw new ServiceError(503);
 const hasLabel=Object.hasOwn(value,'optionLabel'),hasProduct=Object.hasOwn(value,'productTitle');
 if(hasLabel!==hasProduct)throw new ServiceError(503);
 const identity=hasLabel?{productTitle:trimmedText(value.productTitle,120,503),optionLabel:trimmedText(value.optionLabel,120,503)}:{};
 const hasComparison=Object.hasOwn(value,'comparisonPrice');
 let comparisonPrice:Offer['comparisonPrice'];
 if(hasComparison){
  const c=value.comparisonPrice;
  if(!record(c)||Object.keys(c).length!==2||typeof c.kind!=='string'||!['mass','volume','length'].includes(c.kind)||
   !nonnegativeMinor(c.priceMinor))throw new ServiceError(503);
  comparisonPrice={kind:c.kind as 'mass'|'volume'|'length',priceMinor:c.priceMinor};
 }
 const hasCategory=Object.hasOwn(value,'category');
 let category:Offer['category'];
 if(hasCategory){
  const c=value.category;
  if(!record(c)||Object.keys(c).length!==7||!storeId(c.id)||!Array.isArray(c.aliases)||c.aliases.length>8||
   (c.parentId!==null&&!storeId(c.parentId))||!Number.isSafeInteger(c.sortOrder)||
   Number(c.sortOrder)<0||Number(c.sortOrder)>10000||!isProductCategoryIcon(c.icon))
   throw new ServiceError(503);
  const aliases=c.aliases.map(alias=>trimmedText(alias,80,503));
  if(aliases.some(alias=>Array.from(alias).length<3))throw new ServiceError(503);
  category={id:c.id,nameAr:trimmedText(c.nameAr,120,503),nameEn:optionalTrimmedText(c.nameEn,120,false,503),aliases,parentId:c.parentId as number|null,sortOrder:c.sortOrder as number,icon:c.icon};
 }
 const offer={...base,...identity,...(hasOptions?{hasOptions:value.hasOptions as boolean}:{}),...(category?{category}:{}),...(comparisonPrice?{comparisonPrice}:{})};
 const extras=Number(hasCategory)+Number(hasComparison)+Number(hasOptions)+2*Number(hasLabel);
 if(Object.keys(value).length===7+extras)return offer;
 if(Object.keys(value).length!==9+extras||typeof value.centralStockQty!=='number'||!Number.isInteger(value.centralStockQty)||
  value.centralStockQty<0||value.centralStockQty>value.stockQty||!Array.isArray(value.pickupStock)||value.pickupStock.length>30)throw new ServiceError(503);
 const maximum=value.stockQty;
 const ids=new Set<string>();
 const pickupStock=value.pickupStock.map(row=>{
  if(!record(row)||Object.keys(row).length!==2||!isNonNilUuid(row.branchId)||ids.has(row.branchId)||
    !storeId(row.stockQty)||row.stockQty>maximum)throw new ServiceError(503);
  ids.add(row.branchId);
  return {branchId:row.branchId,stockQty:row.stockQty};
 });
 if(Math.max(value.centralStockQty,...pickupStock.map(b=>b.stockQty))!==value.stockQty)throw new ServiceError(503);
 return {...offer,centralStockQty:value.centralStockQty,pickupStock};
}
export function parseCatalogItem(value:unknown):CatalogItem{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==9+Number(Object.hasOwn(value,'stockAttention'))+Number(Object.hasOwn(value,'sharedVariantId'))||
  (Object.hasOwn(value,'sharedVariantId')&&!storeId(value.sharedVariantId))||
  (Object.hasOwn(value,'stockAttention')&&
   (!value.available||(value.stockAttention!=='empty'&&value.stockAttention!=='low')||
    (value.stockAttention==='empty'?value.stockQty!==0:typeof value.stockQty!=='number'||value.stockQty<1||value.stockQty>3)))||
  !storeId(value.id)||!storeId(value.storeId)||!nonnegativeMinor(value.priceMinor)||
  typeof value.currency!=='string'||!/^[A-Z]{3}$/.test(value.currency)||
  typeof value.stockQty!=='number'||!Number.isInteger(value.stockQty)||value.stockQty<0||value.stockQty>2147483647||
  typeof value.available!=='boolean'||
  typeof value.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(value.revision))throw new ServiceError(503);
 return {
  id:value.id,
  storeId:value.storeId,
  title:trimmedText(value.title,120,503),
  unit:trimmedText(value.unit,40,503),
  priceMinor:value.priceMinor,
  currency:value.currency,
  stockQty:value.stockQty,
  available:value.available,
  ...(value.stockAttention==='empty'||value.stockAttention==='low'?{stockAttention:value.stockAttention}:{}),
  ...(storeId(value.sharedVariantId)?{sharedVariantId:value.sharedVariantId}:{}),
  revision:value.revision
 };
}
export function parseCatalogItems(value:unknown):CatalogItem[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parseCatalogItem);
 if(new Set(rows.map(item=>item.id)).size!==rows.length)throw new ServiceError(503);
 return rows;
}
export function validateCatalogInput(body:UpdateCatalogItemInput){
 trimmedText(body.title,120,400);
 trimmedText(body.unit,40,400);
 if(!/^[A-Z]{3}$/.test(body.currency)||!nonnegativeMinor(body.priceMinor)||
  !Number.isInteger(body.stockQty)||body.stockQty<0||body.stockQty>2147483647||
  typeof body.available!=='boolean')throw new ServiceError(400);
}
