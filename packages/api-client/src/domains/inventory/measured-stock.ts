import type {components} from '../../generated/api.generated.ts';
import type {ClientContext} from '../../client-context';
import {ServiceError} from '../../service-error';
import {measurementUnit,validMeasurementKind,validOfferRevision} from '../catalog/measured-quantity';
import {isIsoDate,isNonNilUuid,record,storeId,validDraftText} from '../../validation/primitives';
import {parseStockCountReceipt,parseStockLocationBalances,parseStockReceipt,parseStockTransferReceipt,validCountReason} from './stock-validation';
import {parseStockLotCountPage,parseStockLotCountReceipt} from './stock-lot-count-validation';

type Schemas=components['schemas'];
export type MeasuredStockCommand=Schemas['MeasuredStockCommand'];
export type MeasuredStockCommandResponse=Schemas['MeasuredStockCommandResponse'];
export type MeasuredStockView=Schemas['MeasuredStockView'];
const quantity=(v:unknown,zero=false):v is number=>typeof v==='number'&&Number.isInteger(v)&&v>=(zero?0:1)&&v<=2147483647;
const text=(v:unknown,max:number):v is string=>typeof v==='string'&&v.length>0&&Array.from(v).length<=max&&v.trim()===v&&validDraftText(v);
const keys=(v:Record<string,unknown>,required:string[])=>Object.keys(v).length===required.length&&required.every(k=>Object.hasOwn(v,k));
function fail():never{throw new ServiceError(503)}

export function validMeasuredStockCommand(v:unknown):v is MeasuredStockCommand{
 if(!record(v)||Array.isArray(v)||!validMeasurementKind(v.kind)||!isNonNilUuid(v.requestId))return false;
 const common=['action','kind','requestId'];
 switch(v.action){
 case 'receive':
  return keys(v,[...common,'stockId','quantity','reference'])&&isNonNilUuid(v.stockId)&&quantity(v.quantity)&&text(v.reference,120);
 case 'receive_lot':
  return keys(v,[...common,'stockId','quantity','reference','code','expiresOn'])&&isNonNilUuid(v.stockId)&&quantity(v.quantity)&&
   text(v.reference,120)&&text(v.code,80)&&(v.expiresOn===null||isIsoDate(v.expiresOn));
 case 'transfer':
  return keys(v,[...common,'branchId','direction','quantity','revision'])&&isNonNilUuid(v.branchId)&&
   (v.direction==='to_branch'||v.direction==='from_branch')&&quantity(v.quantity)&&validOfferRevision(v.revision);
 case 'count_central':
  return keys(v,[...common,'stockId','expectedMovement','physicalQty','reason'])&&isNonNilUuid(v.stockId)&&
   validOfferRevision(v.expectedMovement)&&quantity(v.physicalQty,true)&&validCountReason(v.reason);
 case 'count_branch':
  return keys(v,[...common,'stockId','branchId','expectedMovement','physicalQty','reason'])&&isNonNilUuid(v.stockId)&&isNonNilUuid(v.branchId)&&
   validOfferRevision(v.expectedMovement)&&quantity(v.physicalQty,true)&&validCountReason(v.reason);
 case 'adjust_lot':
  return keys(v,[...common,'stockId','lotId','expectedQuantity','quantity','reason'])&&isNonNilUuid(v.stockId)&&isNonNilUuid(v.lotId)&&
   quantity(v.expectedQuantity)&&quantity(v.quantity)&&v.quantity<=v.expectedQuantity&&
   (v.reason==='expired'||v.reason==='damaged'||v.reason==='count_difference');
 case 'count_lot':
  return keys(v,[...common,'stockId','lotId','expectedMovement','physicalQty','reason'])&&isNonNilUuid(v.stockId)&&
   (v.lotId===null||isNonNilUuid(v.lotId))&&validOfferRevision(v.expectedMovement)&&quantity(v.physicalQty,true)&&validCountReason(v.reason);
 default:return false;
 }
}

export function parseMeasuredStockView(v:unknown,store:number,item:number,stock?:string,after?:string):MeasuredStockView{
 if(!record(v)||!keys(v,['locations','countPage'])||!record(v.locations))fail();
 const {kind,baseUnit,basisBase,...base}=v.locations;
 if(!validMeasurementKind(kind)||baseUnit!==measurementUnit(kind)||basisBase!==1000||base.unit!==baseUnit)fail();
 const locations=parseStockLocationBalances(base);
 if(locations.storeId!==store||locations.itemId!==item||locations.unit!==baseUnit)fail();
 const target=stock??locations.stockId;
 const branch=target===locations.stockId?null:locations.branches.find(b=>b.countBasis?.stockId===target);
 if(target!==locations.stockId&&!branch)fail();
 const page=parseStockLotCountPage(v.countPage,target,after);
 if(page.unit!==baseUnit||page.branchId!==(branch?.id??null))fail();
 return {locations:{...locations,kind,baseUnit,basisBase:1000},countPage:page} as MeasuredStockView;
}

export function parseMeasuredStockResponse(v:unknown,store:number,item:number,input:MeasuredStockCommand):MeasuredStockCommandResponse{
 if(!record(v)||!keys(v,['action','receipt'])||v.action!==input.action)fail();
 const unit=measurementUnit(input.kind);
 let receipt:unknown;
 switch(input.action){
 case 'receive':
 case 'receive_lot':{
  let raw=v.receipt;
  if(input.action==='receive_lot'){
   if(!record(raw)||!keys(raw,['receipt','lot'])||!record(raw.lot))fail();
   const l=raw.lot;
   if(!keys(l,['requestId','stockId','code','expiresOn','quantity','unit'])||l.requestId!==input.requestId||
    l.stockId!==input.stockId||l.code!==input.code||l.expiresOn!==input.expiresOn||l.quantity!==input.quantity||l.unit!==unit)fail();
   raw=raw.receipt;
  }
  const r=parseStockReceipt(raw);
  if(r.storeId!==store||r.itemId!==item||r.requestId!==input.requestId||r.stockId!==input.stockId||
   r.quantity!==input.quantity||r.reference!==input.reference||r.unit!==unit||r.branchId!==undefined)fail();
  receipt=v.receipt;break;
 }
 case 'transfer':{
  const r=parseStockTransferReceipt(v.receipt);
  if(r.storeId!==store||r.itemId!==item||r.requestId!==input.requestId||r.branchId!==input.branchId||
   r.direction!==input.direction||r.quantity!==input.quantity||r.unit!==unit)fail();
  receipt=r;break;
 }
 case 'count_central':
 case 'count_branch':{
  const r=parseStockCountReceipt(v.receipt);
  if(r.storeId!==store||r.itemId!==item||r.requestId!==input.requestId||r.stockId!==input.stockId||
   r.branchId!==(input.action==='count_branch'?input.branchId:undefined)||r.expectedMovement!==input.expectedMovement||
   r.physicalQty!==input.physicalQty||r.reason!==input.reason||r.unit!==unit)fail();
  receipt=r;break;
 }
 case 'count_lot':{
  const r=parseStockLotCountReceipt(v.receipt,store,item,input.stockId,input);
  if(r.unit!==unit)fail();receipt=r;break;
 }
 case 'adjust_lot':{
  const r=v.receipt;
  if(!record(r)||!keys(r,['storeId','itemId','requestId','stockId','lotId','quantity','reason','remaining'])||
   r.storeId!==store||r.itemId!==item||r.requestId!==input.requestId||r.stockId!==input.stockId||
   r.lotId!==input.lotId||r.quantity!==input.quantity||r.reason!==input.reason||r.remaining!==input.expectedQuantity-input.quantity)fail();
  receipt=r;break;
 }
 }
 return {action:input.action,receipt} as MeasuredStockCommandResponse;
}

export function measuredStockOperations({api,headers,writeHeaders,bounded}:ClientContext){
 type Session=Parameters<typeof headers>[0];
 return {
  measuredStock:(s:Session,id:number,itemId:number,stockId?:string,after?:string)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(itemId)||(stockId!==undefined&&!isNonNilUuid(stockId))||
    (after!==undefined&&(!stockId||!isNonNilUuid(after))))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/variable-offers/{itemId}/stock',{signal,cache:'no-store',headers:headers(s),
    params:{path:{id,itemId},query:{...(stockId?{stockId}:{}),...(after?{after}:{})}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseMeasuredStockView(r.data,id,itemId,stockId,after);
  }),
  commandMeasuredStock:(s:Session,id:number,itemId:number,body:MeasuredStockCommand)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(itemId)||!validMeasuredStockCommand(body))throw new ServiceError(400);
   const r=await api.POST('/stores/{id}/variable-offers/{itemId}/stock-commands',{signal,headers:writeHeaders(s),
    params:{path:{id,itemId}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseMeasuredStockResponse(r.data,id,itemId,body);
  }),
 };
}
