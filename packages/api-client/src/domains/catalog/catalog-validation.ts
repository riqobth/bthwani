import {parseProductContent} from './product-content';
import {isValidWeeklyHours} from '../merchants/stores-validation';
import {validPreparationIdentityVersion} from './offer-preparation-note';
import {parsePickupBranches} from './pickup-branches';
import {isProductCategoryIcon} from './product-category-tree';
import { ServiceError } from '../../service-error';
import type {CatalogItem,UpdateCatalogItemInput,Offer} from './contracts';
import { record,storeId,nonnegativeMinor,trimmedText,optionalTrimmedText } from '../../validation/primitives';

export function parseOffer(value:unknown):Offer{
 if(!record(value)||!storeId(value.id)||!storeId(value.storeId)||
  !nonnegativeMinor(value.priceMinor)||typeof value.currency!=='string'||!/^[A-Z]{3}$/.test(value.currency))
  throw new ServiceError(503);
 const hasCatalogIdentity=Object.hasOwn(value,'catalogIdentityVersion');
 if(hasCatalogIdentity&&(typeof value.catalogIdentityVersion!=='string'||value.catalogIdentityVersion.length!==64||!/^[a-f0-9]{64}$/.test(value.catalogIdentityVersion)))throw new ServiceError(503);
 const base={id:value.id,storeId:value.storeId,title:trimmedText(value.title,120,503),
  unit:trimmedText(value.unit,40,503),priceMinor:value.priceMinor,currency:value.currency,
  ...parsePickupBranches(value.centralPickup,value.pickupBranchIds),
  ...(hasCatalogIdentity?{catalogIdentityVersion:value.catalogIdentityVersion as string}:{})};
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
 const hasPreparation=Object.hasOwn(value,'preparationNoteAllowed');
 if(hasPreparation!==Object.hasOwn(value,'preparationNoteIdentityVersion')||(hasPreparation&&(value.preparationNoteAllowed!==true||!validPreparationIdentityVersion(value.preparationNoteIdentityVersion))))throw new ServiceError(503);
 const hasLimit=Object.hasOwn(value,'purchaseLimit');
 if(hasLimit&&(!Number.isInteger(value.purchaseLimit)||Number(value.purchaseLimit)<1||Number(value.purchaseLimit)>2147483647))throw new ServiceError(503);
 const hasHours=Object.hasOwn(value,'orderingHours');
 if(hasHours!==Object.hasOwn(value,'orderingHoursOpen')||(hasHours&&typeof value.orderingHoursOpen!=='boolean')||(hasHours&&!isValidWeeklyHours(value.orderingHours)))throw new ServiceError(503);
 const content=parseProductContent(value.content);
 const offer={...base,...(content?{content}:{}),...(hasPreparation?{preparationNoteAllowed:true as const,preparationNoteIdentityVersion:value.preparationNoteIdentityVersion as string}:{}),...(hasHours&&isValidWeeklyHours(value.orderingHours)?{orderingHours:value.orderingHours,orderingHoursOpen:value.orderingHoursOpen as boolean}:{}),...(hasLimit?{purchaseLimit:value.purchaseLimit as number}:{}),...identity,...(hasOptions?{hasOptions:value.hasOptions as boolean}:{}),...(category?{category}:{}),...(comparisonPrice?{comparisonPrice}:{})};
 const extras=Number(content!==undefined)+2*Number(hasPreparation)+Number(hasCategory)+Number(hasComparison)+Number(hasOptions)+Number(hasLimit)+2*Number(hasHours)+2*Number(hasLabel)+Number(hasCatalogIdentity);
 if(Object.keys(value).length!==8+extras)throw new ServiceError(503);
 return offer;
}
export function parseCatalogItem(value:unknown):CatalogItem{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==10+Number(Object.hasOwn(value,'stockAttention'))||
  !storeId(value.variantId)||
  (Object.hasOwn(value,'stockAttention')&&
   (!value.available||(value.stockAttention!=='empty'&&value.stockAttention!=='low')||
    (value.stockAttention==='empty'?value.stockQty!==0:typeof value.stockQty!=='number'||value.stockQty<1)))||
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
  variantId:value.variantId,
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
 if(!/^[A-Z]{3}$/.test(body.currency)||!nonnegativeMinor(body.priceMinor)||body.priceMinor<1||
  typeof body.available!=='boolean'||!/^[1-9][0-9]{0,18}$/.test(body.revision))throw new ServiceError(400);
}
