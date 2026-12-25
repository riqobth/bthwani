import {parseOrderTenderSplit} from './commerce';
import type {components,operations} from "../generated/api.generated";
const record=(v:unknown):v is Record<string,unknown>=>typeof v==="object"&&v!==null;
const storeId=(v:unknown):v is number=>typeof v==="number"&&Number.isSafeInteger(v)&&v>=1;
export type OperatorOrderMonitorRow=components["schemas"]["OperatorOrderMonitorRow"];
export type OperatorOrderMonitorPage=components["schemas"]["OperatorOrderMonitorPage"];
export type OperatorOrderMonitorFilters=NonNullable<operations["ListOperatorOrderMonitor"]["parameters"]["query"]>;
const monitorStatuses=new Set(["pending","accepted","ready","completed","cancelled","rejected"]);
const monitorStages=new Set(["unassigned","offered","expired","assigned","authorized","picked_up","delivered"]);
function validMonitorRow(v:unknown):v is OperatorOrderMonitorRow {
 if(!record(v))return false;
 if(v.paymentSplit!==undefined){
  if(v.handoverMethod!=="delivery"||v.deliverySource!=="bthwani")return false;
  try{parseOrderTenderSplit(v.paymentSplit,v.totalMinor,v.currency)}catch{return false}
 }
 return record(v)&&storeId(v.id)&&storeId(v.storeId)&&typeof v.storeName==="string"&&v.storeName.length>0&&
  typeof v.status==="string"&&monitorStatuses.has(v.status)&&typeof v.currency==="string"&&/^[A-Z]{3}$/.test(v.currency)&&
  typeof v.totalMinor==="number"&&Number.isSafeInteger(v.totalMinor)&&v.totalMinor>=0&&typeof v.revision==="string"&&/^[1-9][0-9]*$/.test(v.revision)&&
  typeof v.createdAt==="string"&&Number.isFinite(Date.parse(v.createdAt))&&
  (v.handoverMethod===undefined||v.handoverMethod==="pickup"||v.handoverMethod==="delivery")&&
  (v.deliverySource===undefined||v.deliverySource==="bthwani"||v.deliverySource==="store")&&
  (v.deliveryStage===undefined||typeof v.deliveryStage==="string"&&monitorStages.has(v.deliveryStage))&&
  (v.paymentStatus===undefined||typeof v.paymentStatus==="string"&&
   ["unpaid","not_required","held","released","settled","cash_collected","cash_handed_over","cash_due"].includes(v.paymentStatus))&&
  (v.captainId===undefined||storeId(v.captainId))&&
  Object.keys(v).every(k=>["id","storeId","storeName","status","currency","totalMinor","revision","createdAt","handoverMethod","deliverySource","deliveryStage","captainId","paymentStatus","paymentSplit"].includes(k));
}
export function validOperatorOrderMonitorFilters(filters:OperatorOrderMonitorFilters):boolean {
 return ![filters.before,filters.orderId,filters.storeId].some(n=>n!==undefined&&!storeId(n))&&
  (filters.status===undefined||monitorStatuses.has(filters.status))&&
  (filters.stage===undefined||filters.stage==="all"||monitorStages.has(filters.stage));
}
export function validOperatorOrderMonitorPage(page:unknown,filters:OperatorOrderMonitorFilters):page is OperatorOrderMonitorPage {
 if(!record(page)||Object.keys(page).some(k=>k!=="items"&&k!=="more")||
  !Array.isArray(page.items)||page.items.length>20||typeof page.more!=="boolean"||
  page.more&&page.items.length!==20||!page.items.every(validMonitorRow))return false;
 const items=page.items as OperatorOrderMonitorRow[];
 return !items.some((row,i)=>i>0&&row.id>=(items[i-1]?.id??0)||
  filters.before!==undefined&&row.id>=filters.before||filters.orderId!==undefined&&row.id!==filters.orderId||
  filters.storeId!==undefined&&row.storeId!==filters.storeId||filters.status!==undefined&&row.status!==filters.status||
  filters.stage!==undefined&&(row.handoverMethod!=="delivery"||filters.stage!=="all"&&(row.deliveryStage??"unassigned")!==filters.stage));
}
