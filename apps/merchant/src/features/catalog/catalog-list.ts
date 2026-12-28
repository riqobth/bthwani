import type {CatalogItem} from '@bthwani/api-client';

export const catalogPageSize=20;

// Ignore Arabic vowel marks and tatweel while keeping distinct letters intact.
export function catalogSearchText(value:string){
 return value.normalize('NFKC').toLowerCase().replace(/\u0640|[\u064B-\u065F\u0670]/g,'').trim();
}
export function filterCatalog(items:readonly CatalogItem[],query:string){
 const words=catalogSearchText(query).split(/\s+/).filter(Boolean);
 if(!words.length)return [...items];
 return items.filter(item=>{
  const text=catalogSearchText(item.title+' '+item.unit+' '+item.currency);
  return words.every(word=>text.includes(word));
 });
}
export function catalogPage(items:readonly CatalogItem[],page:number,selectedId?:number|null){
 const count=Math.max(1,Math.ceil(items.length/catalogPageSize));
 const selected=selectedId==null?-1:items.findIndex(item=>item.id===selectedId);
 const index=selected>=0?Math.floor(selected/catalogPageSize):Math.max(0,Math.min(page,count-1));
 return {index,count,items:items.slice(index*catalogPageSize,(index+1)*catalogPageSize)};
}

// The catalog owner supplies the stock signal with the current offer.
export type StockReviewFilter='all'|'empty'|'low';
export type ReorderNavigation={itemId:number;stockId:string;measured:boolean};
export type CatalogStockRequest=number|StockReviewFilter|ReorderNavigation;
export function catalogNeedingStockReview(items:readonly CatalogItem[],filter:StockReviewFilter='all'){
 return items.filter(item=>item.stockAttention!==undefined&&(filter==='all'||item.stockAttention===filter));
}
export function stockReviewCounts(items:readonly CatalogItem[]){
 const counts={empty:0,low:0};
 for(const item of items)if(item.stockAttention)counts[item.stockAttention]++;
 return counts;
}

export type CatalogStatusFilter='all'|'active'|'inactive';
export function filterCatalogByStatus(items:readonly CatalogItem[],status:CatalogStatusFilter){
 if(status==='active')return items.filter(item=>item.available);
 if(status==='inactive')return items.filter(item=>!item.available);
 return [...items];
}
export function catalogStatusCounts(items:readonly CatalogItem[]){
 let active=0,inactive=0;
 for(const item of items){if(item.available)active++;else inactive++;}
 return {all:items.length,active,inactive};
}

export type CatalogOrder='original'|'name'|'quantity';
const catalogCollator=new Intl.Collator('ar',{numeric:true,sensitivity:'base'});
export function orderCatalog(items:readonly CatalogItem[],order:CatalogOrder){
 if(order==='original')return [...items];
 return [...items].sort((a,b)=>
  (order==='quantity'?a.stockQty-b.stockQty:catalogCollator.compare(a.title,b.title))||a.id-b.id);
}
