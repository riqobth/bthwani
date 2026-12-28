import type {StorePerformance,StorePerformanceDays} from '../domains/commerce/contracts';
import { ServiceError } from '../service-error';
import { measurementUnit, validMeasurementKind } from '../domains/catalog/measured-quantity';
import { orderStatuses } from '../domains/commerce/order-status-validation';
import { nonnegativeMinor, record, storeId, trimmedText } from '../validation/primitives';

const storePerformanceDays=new Set([7,30]);
export function validStorePerformanceDays(value:unknown):value is StorePerformanceDays {
 return typeof value==='number'&&storePerformanceDays.has(value);
}
export function parseStorePerformance(value:unknown,id:number,days:StorePerformanceDays):StorePerformance {
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==7||
    value.storeId!==id||value.days!==days||
    typeof value.from!=='string'||!Number.isFinite(Date.parse(value.from))||
    typeof value.until!=='string'||!Number.isFinite(Date.parse(value.until))||
    Date.parse(value.until)-Date.parse(value.from)!==days*86400000)throw new ServiceError(503);
 if(!record(value.counts)||Array.isArray(value.counts)||Object.keys(value.counts).length!==orderStatuses.size)throw new ServiceError(503);
 for(const status of orderStatuses){
  const count=value.counts[status];
  if(typeof count!=='number'||!Number.isSafeInteger(count)||count<0)throw new ServiceError(503);
 }
 if(!Array.isArray(value.completedSales))throw new ServiceError(503);
 const currencies=new Set<string>();
 for(const row of value.completedSales){
  if(!record(row)||Array.isArray(row)||Object.keys(row).length!==3||
     typeof row.currency!=='string'||!/^[A-Z]{3}$/.test(row.currency)||currencies.has(row.currency)||
     typeof row.orderCount!=='number'||!Number.isSafeInteger(row.orderCount)||row.orderCount<1||
     !nonnegativeMinor(row.totalMinor))throw new ServiceError(503);
  currencies.add(row.currency);
 }
 if(!Array.isArray(value.topItems)||value.topItems.length>5)throw new ServiceError(503);
 for(const row of value.topItems){
  if(!record(row)||Array.isArray(row)||Object.keys(row).length!==5+Number(Object.hasOwn(row,'measurementKind'))||!storeId(row.itemId)||
     (Object.hasOwn(row,'measurementKind')&&(!validMeasurementKind(row.measurementKind)||row.unit!==measurementUnit(row.measurementKind)))||
     typeof row.quantity!=='number'||!Number.isSafeInteger(row.quantity)||row.quantity<1||
     typeof row.orderCount!=='number'||!Number.isSafeInteger(row.orderCount)||row.orderCount<1)throw new ServiceError(503);
  trimmedText(row.title,120,503);
  trimmedText(row.unit,40,503);
 }
 return value as unknown as StorePerformance;
}

const platformSnapshotKeys=['publishedStores','pendingStores','activeCaptains','openSupportCases','unsettledOrders'] as const;
const demandHeatmapSlots=new Set(['overnight','morning','afternoon','evening']);
export function parseOperatorPlatformAnalytics(value:unknown,days:StorePerformanceDays):import('./platform-analytics').OperatorPlatformAnalytics {
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==8||
    value.days!==days||
    typeof value.from!=='string'||!Number.isFinite(Date.parse(value.from))||
    typeof value.until!=='string'||!Number.isFinite(Date.parse(value.until))||
    Date.parse(value.until)-Date.parse(value.from)!==days*86400000)throw new ServiceError(503);
 if(!record(value.counts)||Array.isArray(value.counts)||Object.keys(value.counts).length!==orderStatuses.size)throw new ServiceError(503);
 for(const status of orderStatuses){
  const count=value.counts[status];
  if(typeof count!=='number'||!Number.isSafeInteger(count)||count<0)throw new ServiceError(503);
 }
 if(!Array.isArray(value.completedSales))throw new ServiceError(503);
 const sales=new Map<string,{orders:bigint;minor:bigint}>();
 let completed=0n;
 for(const row of value.completedSales){
  if(!record(row)||Array.isArray(row)||Object.keys(row).length!==3||
     typeof row.currency!=='string'||!/^[A-Z]{3}$/.test(row.currency)||sales.has(row.currency)||
     typeof row.orderCount!=='number'||!Number.isSafeInteger(row.orderCount)||row.orderCount<1||
     !nonnegativeMinor(row.totalMinor))throw new ServiceError(503);
  const orders=BigInt(row.orderCount),minor=BigInt(row.totalMinor);
  sales.set(row.currency,{orders,minor});
  completed+=orders;
 }
 if(completed!==BigInt(Number(value.counts.completed)))throw new ServiceError(503);
 if(!Array.isArray(value.topStores)||value.topStores.length>5)throw new ServiceError(503);
 const ranked=new Set<string>();
 const rankedTotals=new Map<string,{orders:bigint;minor:bigint}>();
 for(const row of value.topStores){
  if(!record(row)||Array.isArray(row)||Object.keys(row).length!==5||!storeId(row.storeId)||
     typeof row.completedOrders!=='number'||!Number.isSafeInteger(row.completedOrders)||row.completedOrders<1||
     typeof row.currency!=='string'||!/^[A-Z]{3}$/.test(row.currency)||
     !nonnegativeMinor(row.totalMinor))throw new ServiceError(503);
  trimmedText(row.storeName,160,503);
  const key=row.storeId+':'+row.currency;
  const sale=sales.get(row.currency);
  if(ranked.has(key)||!sale)throw new ServiceError(503);
  ranked.add(key);
  const previous=rankedTotals.get(row.currency)??{orders:0n,minor:0n};
  const total={orders:previous.orders+BigInt(row.completedOrders),minor:previous.minor+BigInt(row.totalMinor)};
  if(total.orders>sale.orders||total.minor>sale.minor)throw new ServiceError(503);
  rankedTotals.set(row.currency,total);
 }
 if(!record(value.platform)||Array.isArray(value.platform)||Object.keys(value.platform).length!==platformSnapshotKeys.length)throw new ServiceError(503);
 for(const key of platformSnapshotKeys){
  const count=value.platform[key];
  if(typeof count!=='number'||!Number.isSafeInteger(count)||count<0)throw new ServiceError(503);
 }
 if(!Array.isArray(value.demandHeatmap)||value.demandHeatmap.length>60)throw new ServiceError(503);
 const heatKeys=new Set<string>();
 for(const cell of value.demandHeatmap){
  if(!record(cell)||Array.isArray(cell)||Object.keys(cell).length!==6||
     !storeId(cell.serviceAreaId)||typeof cell.timeSlot!=='string'||!demandHeatmapSlots.has(cell.timeSlot)||
     typeof cell.orderCount!=='number'||!Number.isSafeInteger(cell.orderCount)||cell.orderCount<1||
     typeof cell.completedOrders!=='number'||!Number.isSafeInteger(cell.completedOrders)||
     cell.completedOrders<0||cell.completedOrders>cell.orderCount)throw new ServiceError(503);
  trimmedText(cell.cityName,120,503);
  trimmedText(cell.areaName,120,503);
  const hKey=`${cell.serviceAreaId}:${cell.timeSlot}`;
  if(heatKeys.has(hKey))throw new ServiceError(503);
  heatKeys.add(hKey);
 }
 return value as unknown as import('./platform-analytics').OperatorPlatformAnalytics;
}

export function parseStoreStockPriorities(value:unknown,id:number,days:StorePerformanceDays):import('../domains/inventory/contracts').StoreStockPriorities {
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==2||!Array.isArray(value.priorities)||value.priorities.length>5)
  throw new ServiceError(503);
 const performance=parseStorePerformance(value.performance,id,days);
 const seen=new Set<number>();
 let previous:{attention:string;orderCount:number;stockQty:number;itemId:number}|undefined;
 const priorities=value.priorities.map(row=>{
  if(!record(row)||Array.isArray(row)||Object.keys(row).length!==6||!storeId(row.itemId)||seen.has(row.itemId)||
   !nonnegativeMinor(row.stockQty)||!storeId(row.orderCount)||
   (row.attention!=='empty'&&row.attention!=='low')||(row.attention==='empty')!==(row.stockQty===0))
   throw new ServiceError(503);
  const title=trimmedText(row.title,120,503),unit=trimmedText(row.unit,40,503);
  if(!performance.topItems.some(item=>item.itemId===row.itemId&&item.title===title&&item.unit===unit&&
    item.measurementKind===undefined&&item.orderCount===row.orderCount))throw new ServiceError(503);
  const current={attention:row.attention,orderCount:row.orderCount,stockQty:row.stockQty,itemId:row.itemId};
  if(previous){
   const rank=(x:typeof current)=>x.attention==='empty'?0:1;
   if(rank(previous)>rank(current)||(rank(previous)===rank(current)&&
    (previous.orderCount<current.orderCount||(previous.orderCount===current.orderCount&&
     (previous.stockQty>current.stockQty||(previous.stockQty===current.stockQty&&previous.itemId>=current.itemId))))))
    throw new ServiceError(503);
  }
  seen.add(row.itemId);previous=current;
  return {itemId:row.itemId,title,unit,stockQty:row.stockQty,orderCount:row.orderCount,attention:row.attention as 'empty'|'low'};
 });
 return {performance,priorities};
}
