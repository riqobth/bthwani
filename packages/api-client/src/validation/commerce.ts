import { parseAssignedVehicle } from './assigned-vehicle';
import type { AfterDeliveryReason,AfterDeliveryReview,AppliedOrderCoupon,DeliveryDestinationInput,DeliverySource,HandoverMethod,Order,OrderDeliveryDestination,OrderLineItem,ReturnCondition,ReturnInspection,ReviewedCheckout,StorePerformance,StorePerformanceDays } from '../contracts';
import { ServiceError } from '../service-error';
import {measurementUnit,parseMeasuredQuantity,sameMeasuredQuantity,validMeasurementKind} from '../measured-quantity';
import { parseCentralPickup,parsePickupLocation,parsePickupSelection } from './branches';
import { isNonNilUuid,nonnegativeMinor,record,storeId,trimmedText } from './primitives';

const orderStatuses=new Set(['pending','accepted','ready','completed','cancelled','rejected']);
export function parseOrderLineItem(value:unknown):OrderLineItem{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==6+Number(Object.hasOwn(value,'packMeasurement'))+Number(Object.hasOwn(value,'measuredQuantity'))||
  !storeId(value.itemId)||!nonnegativeMinor(value.unitPriceMinor)||!nonnegativeMinor(value.lineTotalMinor)||
  typeof value.quantity!=='number'||!Number.isInteger(value.quantity)||value.quantity<1||value.quantity>10000)throw new ServiceError(503);
 const measurement=value.packMeasurement;
 const measured=value.measuredQuantity===undefined?undefined:parseMeasuredQuantity(value.measuredQuantity);
 if(measured&&(measurement!==undefined||value.quantity!==1||value.unitPriceMinor!==measured.amountMinor||
  value.lineTotalMinor!==measured.amountMinor||value.unit!==`${measured.requestedBase} ${measured.baseUnit}`))throw new ServiceError(503);
 if(measurement!==undefined&&(!record(measurement)||Object.keys(measurement).length!==2||
  typeof measurement.kind!=='string'||!['mass','volume','length'].includes(measurement.kind)||
  !Number.isSafeInteger(measurement.baseAmount)||Number(measurement.baseAmount)<1))throw new ServiceError(503);
 return {
  itemId:value.itemId,
  title:trimmedText(value.title,120,503),
  unit:trimmedText(value.unit,40,503),
  unitPriceMinor:value.unitPriceMinor,
  quantity:value.quantity,
  lineTotalMinor:value.lineTotalMinor,
  ...(measured===undefined?{}:{measuredQuantity:measured}),
  ...(measurement!==undefined?{packMeasurement:measurement as NonNullable<OrderLineItem['packMeasurement']>}: {})
 };
}
function deliveryPin(value:Record<string,unknown>,base:number,status:number):{latitude?:number;longitude?:number}{
 const hasLat=Object.hasOwn(value,'latitude'),hasLon=Object.hasOwn(value,'longitude');
 if(!hasLat&&!hasLon&&Object.keys(value).length===base)return {};
 if(!hasLat||!hasLon||Object.keys(value).length!==base+2||
  typeof value.latitude!=='number'||!Number.isFinite(value.latitude)||Math.abs(value.latitude)>90||
  typeof value.longitude!=='number'||!Number.isFinite(value.longitude)||Math.abs(value.longitude)>180)throw new ServiceError(status);
 return {latitude:value.latitude,longitude:value.longitude};
}
export function parseOrderDeliveryDestination(value:unknown):OrderDeliveryDestination{
 if(!record(value)||Array.isArray(value)||!storeId(value.serviceAreaId))throw new ServiceError(503);
 return {
  serviceAreaId:value.serviceAreaId,
  cityName:trimmedText(value.cityName,100,503),
  serviceAreaName:trimmedText(value.serviceAreaName,100,503),
  address:trimmedText(value.address,240,503),
  recipientName:trimmedText(value.recipientName,100,503),
  ...deliveryPin(value,5,503),
 };
}

function parseDeliveryDestinationInput(value:unknown,status:number):DeliveryDestinationInput{
 if(!record(value)||Array.isArray(value)||!storeId(value.serviceAreaId))throw new ServiceError(status);
 return {
  serviceAreaId:value.serviceAreaId,
  address:trimmedText(value.address,240,status),
  recipientName:trimmedText(value.recipientName,100,status),
  ...deliveryPin(value,3,status),
 };
}

export function isReviewReason(value:unknown):value is AfterDeliveryReason{
 return value==='missing_item'||value==='wrong_item'||value==='damaged_item';
}
export function parseAfterDeliveryReview(value:unknown):AfterDeliveryReview{
 if(!record(value)||Object.keys(value).length!==4||!storeId(value.orderId)||!isReviewReason(value.reason)||
    typeof value.submittedAt!=='string'||!Number.isFinite(Date.parse(value.submittedAt))||
    (value.acknowledgedAt!==null&&(typeof value.acknowledgedAt!=='string'||!Number.isFinite(Date.parse(value.acknowledgedAt))||
    Date.parse(value.acknowledgedAt)<Date.parse(value.submittedAt))))throw new ServiceError(503);
 return {orderId:value.orderId,reason:value.reason,submittedAt:value.submittedAt,acknowledgedAt:value.acknowledgedAt};
}

export function validReturnCondition(value:unknown):value is ReturnCondition{
 return value==='damaged'||value==='different_item'||value==='apparently_intact'||value==='inconclusive';
}
export function parseReturnInspection(value:unknown):ReturnInspection{
 if(!record(value)||Object.keys(value).length!==6||!storeId(value.orderId)||!storeId(value.itemId)||
  typeof value.quantity!=='number'||!Number.isInteger(value.quantity)||value.quantity<1||value.quantity>10000||
  typeof value.receivedAt!=='string'||!Number.isFinite(Date.parse(value.receivedAt))||
  (value.condition===null?value.inspectedAt!==null:!validReturnCondition(value.condition)||
   typeof value.inspectedAt!=='string'||!Number.isFinite(Date.parse(value.inspectedAt))||
   Date.parse(value.inspectedAt)<Date.parse(value.receivedAt)))throw new ServiceError(503);
 return value as unknown as ReturnInspection;
}

function parseAppliedOrderCoupon(value:unknown):AppliedOrderCoupon{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==8||
  typeof value.code!=='string'||!/^[A-Z0-9_-]{3,32}$/.test(value.code)||
  value.fundingSource!=='merchant'||
  (value.discountType!=='fixed_minor'&&value.discountType!=='percent_bps')||
  typeof value.discountValue!=='number'||!Number.isSafeInteger(value.discountValue)||value.discountValue<1||
  !nonnegativeMinor(value.subtotalMinor)||!nonnegativeMinor(value.discountMinor)||!nonnegativeMinor(value.finalTotalMinor)||
  value.discountMinor>value.subtotalMinor||value.finalTotalMinor!==value.subtotalMinor-value.discountMinor)throw new ServiceError(503);
 return {
  code:value.code,
  title:trimmedText(value.title,80,503),
  fundingSource:'merchant',
  discountType:value.discountType,
  discountValue:value.discountValue,
  subtotalMinor:value.subtotalMinor,
  discountMinor:value.discountMinor,
  finalTotalMinor:value.finalTotalMinor,
 };
}

export function parseOrderTenderSplit(value:unknown,total:unknown,currency:unknown):NonNullable<Order['paymentSplit']>{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==4||
  !nonnegativeMinor(value.walletMinor)||value.walletMinor<1||!nonnegativeMinor(value.cashMinor)||value.cashMinor<1||
  !nonnegativeMinor(total)||value.walletMinor>=total||value.cashMinor!==total-value.walletMinor||
  value.currency!==currency||typeof currency!=='string'||!/^[A-Z]{3}$/.test(currency)||
  !['unpaid','wallet_held','cash_collected','settled','released'].includes(String(value.state)))throw new ServiceError(503);
 return {walletMinor:value.walletMinor,cashMinor:value.cashMinor,currency,state:value.state as NonNullable<Order['paymentSplit']>['state']};
}
export function parseOrder(value:unknown):Order{
 if(!record(value)||Array.isArray(value))throw new ServiceError(503);
 const delivery=value.deliveryStatus;
 if(delivery!==undefined&&(
  typeof delivery!=='string'||!['offered','assigned','authorized','picked_up','delivered','expired','withdrawn'].includes(delivery)||
  value.status!==(delivery==='delivered'?'completed':'ready')
 ))throw new ServiceError(503);
 const assignedVehicle=parseAssignedVehicle(value.assignedVehicle);
 if(assignedVehicle&&(!delivery||!['assigned','authorized','picked_up','delivered'].includes(String(delivery))))throw new ServiceError(503);
 const payment=value.paymentStatus;
 const paymentSplit=value.paymentSplit===undefined?undefined:parseOrderTenderSplit(value.paymentSplit,value.totalMinor,value.currency);
 if(payment!==undefined&&(typeof payment!=='string'||!['unpaid','held','released','settled','not_required','cash_collected','cash_handed_over','cash_due'].includes(payment)))throw new ServiceError(503);
 const handoverMethod=value.handoverMethod;
 const deliverySource=value.deliverySource;
 if(deliverySource!==undefined&&deliverySource!=='bthwani'&&deliverySource!=='store')throw new ServiceError(503);
 if(handoverMethod!==undefined&&(handoverMethod!=='pickup'&&handoverMethod!=='delivery'))throw new ServiceError(503);
 if((payment==='cash_collected'||payment==='cash_handed_over')&&
    (value.status!=='completed'||handoverMethod==='pickup'))throw new ServiceError(503);
 if(payment==='cash_due'&&(handoverMethod!=='delivery'||deliverySource!=='bthwani'||!['pending','accepted','ready','completed'].includes(String(value.status))||typeof value.totalMinor!=='number'||value.totalMinor<=0))throw new ServiceError(503);
 if(paymentSplit&&(handoverMethod!=='delivery'||deliverySource!=='bthwani'))throw new ServiceError(503);
 if(paymentSplit&&payment!==undefined&&payment!==({
  unpaid:'unpaid',wallet_held:'held',cash_collected:'cash_collected',settled:'settled',released:'released'
 } as const)[paymentSplit.state])throw new ServiceError(503);
 if(handoverMethod!=='delivery'&&deliverySource!==undefined)throw new ServiceError(503);
 const hasDestination=value.deliveryDestination!==undefined;
 if(hasDestination&&handoverMethod!=='delivery')throw new ServiceError(503);
 if(handoverMethod==='delivery'&&!hasDestination)throw new ServiceError(503);
 const deliveryDestination=hasDestination?parseOrderDeliveryDestination(value.deliveryDestination):undefined;
 const pickupLocation=value.pickupLocation===undefined?undefined:parsePickupLocation(value.pickupLocation);
 const centralPickup=value.centralPickup===undefined?undefined:parseCentralPickup(value.centralPickup,503);
 if((pickupLocation||centralPickup)&&handoverMethod!=='pickup'||pickupLocation&&centralPickup)throw new ServiceError(503);

 const review=value.afterDeliveryReview===undefined?undefined:parseAfterDeliveryReview(value.afterDeliveryReview);
 if(review&&(value.status!=='completed'||review.orderId!==value.id))throw new ServiceError(503);
 const appliedCoupon=value.appliedCoupon===undefined?undefined:parseAppliedOrderCoupon(value.appliedCoupon);
 if(Object.keys(value).length!==7+Number(review!==undefined)+Number(value.returnedItems!==undefined)+Number(delivery!==undefined)+Number(payment!==undefined)+Number(handoverMethod!==undefined)+Number(hasDestination)+Number(deliverySource!==undefined)+Number(pickupLocation!==undefined)+Number(centralPickup!==undefined)+Number(appliedCoupon!==undefined)+Number(assignedVehicle!==undefined)+Number(paymentSplit!==undefined)||
  !storeId(value.id)||!storeId(value.storeId)||!nonnegativeMinor(value.totalMinor)||
  typeof value.status!=='string'||!orderStatuses.has(value.status)||
  typeof value.currency!=='string'||!/^[A-Z]{3}$/.test(value.currency)||
  typeof value.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(value.revision)||
  !Array.isArray(value.items))throw new ServiceError(503);
 if(appliedCoupon&&appliedCoupon.finalTotalMinor!==value.totalMinor)throw new ServiceError(503);
 if(payment!==undefined&&((payment==='not_required')!==(value.totalMinor===0)))throw new ServiceError(503);
 if(value.totalMinor===0&&(delivery!==undefined||handoverMethod==='delivery'))throw new ServiceError(503);
 const lines=value.items.map(parseOrderLineItem);
 const measured=lines.some(line=>line.measuredQuantity!==undefined);
 if((centralPickup&&!measured)||(measured&&(!pickupLocation&&!centralPickup||lines.length!==1)))throw new ServiceError(503);
 let returnedItems:ReturnInspection[]|undefined;
 if(value.returnedItems!==undefined){
  if(!review?.acknowledgedAt||review.reason==='missing_item'||!Array.isArray(value.returnedItems)||
     value.returnedItems.length<1||value.returnedItems.length>50)throw new ServiceError(503);
  returnedItems=value.returnedItems.map(parseReturnInspection);
  const sold=new Map(lines.map(line=>[line.itemId,line.quantity]));
  for(const row of returnedItems){
   if(row.orderId!==value.id||row.quantity>(sold.get(row.itemId)??0)||Date.parse(row.receivedAt)<Date.parse(review.acknowledgedAt))throw new ServiceError(503);
   sold.delete(row.itemId);
  }
 }
 return {
  id:value.id,
  storeId:value.storeId,
  ...(assignedVehicle===undefined?{}:{assignedVehicle}),
  status:value.status as Order['status'],
  ...(paymentSplit===undefined?{}:{paymentSplit}),
  ...(payment===undefined?{}:{paymentStatus:payment as NonNullable<Order['paymentStatus']>}),
  ...(delivery===undefined?{}:{deliveryStatus:delivery as NonNullable<Order['deliveryStatus']>}),
  ...(handoverMethod===undefined?{}:{handoverMethod:handoverMethod as HandoverMethod}),
  ...(handoverMethod==='delivery'?{deliverySource:(deliverySource??'store') as DeliverySource}:{}),
  ...(deliveryDestination===undefined?{}:{deliveryDestination}),
  ...(pickupLocation===undefined?{}:{pickupLocation}),
  ...(centralPickup===undefined?{}:{centralPickup}),
  ...(review===undefined?{}:{afterDeliveryReview:review}),
  ...(returnedItems===undefined?{}:{returnedItems}),
  ...(appliedCoupon===undefined?{}:{appliedCoupon}),
  currency:value.currency,
  totalMinor:value.totalMinor,
  revision:value.revision,
  items:lines
 };
}
export function customerOrder(value:unknown){
 const order=parseOrder(value);
 const lineSum=order.items.reduce((sum,i)=>sum+i.lineTotalMinor,0);
 const expectedTotal=order.appliedCoupon?order.appliedCoupon.finalTotalMinor:lineSum;
 if(!order.paymentStatus||!order.items.length||new Set(order.items.map(i=>i.itemId)).size!==order.items.length||
    order.items.some(i=>i.unitPriceMinor*i.quantity!==i.lineTotalMinor)||
    (order.appliedCoupon&&order.appliedCoupon.subtotalMinor!==lineSum)||
    expectedTotal!==order.totalMinor)throw new ServiceError(503);
 return order;
}
export function parseOrders(value:unknown,parse=parseOrder):Order[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parse);
 if(new Set(rows.map(o=>o.id)).size!==rows.length)throw new ServiceError(503);
 return rows;
}

export function parseReviewedCheckout(value:unknown,status=503):ReviewedCheckout{
 if(!record(value)||Array.isArray(value)||
  !isNonNilUuid(value.requestId)||!storeId(value.storeId)||!Array.isArray(value.items)||value.items.length<1||value.items.length>50)throw new ServiceError(status);
 const hasHandover=value.handoverMethod!==undefined;
 const hasDest=value.deliveryDestination!==undefined;
 const savedAddressId=value.savedAddressId;
 if(savedAddressId!==undefined&&(!storeId(savedAddressId)||!hasDest))throw new ServiceError(status);
 const pickupSelection=value.pickupSelection===undefined?undefined:parsePickupSelection(value.pickupSelection,status);
 const centralPickup=value.centralPickup===undefined?undefined:parseCentralPickup(value.centralPickup,status);
 const hasSource=value.deliverySource!==undefined;
 const deliverySource=value.deliverySource;
 const paymentMode=value.paymentMode;
 const riskConfirmed=value.riskConfirmed;
 const walletMinor=value.walletMinor;
 const campaignId=value.campaignId;
 if(campaignId!==undefined&&!storeId(campaignId))throw new ServiceError(status);
 if(riskConfirmed!==undefined&&(typeof riskConfirmed!=='boolean'||(riskConfirmed&&paymentMode!=='cash'&&paymentMode!=='mixed')))throw new ServiceError(status);
 if(paymentMode!==undefined&&paymentMode!=='wallet'&&paymentMode!=='cash'&&paymentMode!=='mixed')throw new ServiceError(status);
 if((paymentMode==='cash'||paymentMode==='mixed')&&(value.handoverMethod!=='delivery'||deliverySource!=='bthwani'))throw new ServiceError(status);
 if(paymentMode==='mixed'?(typeof walletMinor!=='number'||!Number.isSafeInteger(walletMinor)||walletMinor<1):walletMinor!==undefined)throw new ServiceError(status);
 const hasCoupon=value.couponCode!==undefined;
 const couponCode=hasCoupon&&typeof value.couponCode==='string'?value.couponCode.trim().toUpperCase():undefined;
 if(hasCoupon&&(!couponCode||!/^[A-Z0-9_-]{3,32}$/.test(couponCode)))throw new ServiceError(status);
 if(hasSource&&deliverySource!=='bthwani'&&deliverySource!=='store')throw new ServiceError(status);
 if(value.handoverMethod!=='delivery'&&hasSource)throw new ServiceError(status);
 if(Object.keys(value).length!==3+Number(hasHandover)+Number(hasDest)+Number(hasSource)+Number(pickupSelection!==undefined)+Number(centralPickup!==undefined)+Number(hasCoupon)+Number(paymentMode!==undefined)+Number(riskConfirmed!==undefined)+Number(savedAddressId!==undefined)+Number(walletMinor!==undefined)+Number(campaignId!==undefined))throw new ServiceError(status);
 const handoverMethod=value.handoverMethod;
 if(hasHandover&&handoverMethod!=='pickup'&&handoverMethod!=='delivery')throw new ServiceError(status);
 if((pickupSelection||centralPickup)&&handoverMethod!=='pickup'||pickupSelection&&centralPickup)throw new ServiceError(status);
 if(hasDest&&handoverMethod!=='delivery')throw new ServiceError(status);
 if(handoverMethod==='delivery'&&!hasDest)throw new ServiceError(status);
 const deliveryDestination=hasDest?parseDeliveryDestinationInput(value.deliveryDestination,status):undefined;
 const items:ReviewedCheckout['items']=value.items.map((i:unknown)=>{
  if(!record(i)||Array.isArray(i)||Object.keys(i).length!==3+Number(Object.hasOwn(i,'measuredQuantity'))||!storeId(i.itemId)||
   typeof i.quantity!=='number'||!Number.isInteger(i.quantity)||i.quantity<1||i.quantity>10000||
   !record(i.expected)||Array.isArray(i.expected)||Object.keys(i.expected).length!==4||
   !nonnegativeMinor(i.expected.priceMinor)||typeof i.expected.currency!=='string'||!/^[A-Z]{3}$/.test(i.expected.currency))throw new ServiceError(status);
  const measured=i.measuredQuantity===undefined?undefined:parseMeasuredQuantity(i.measuredQuantity,status);
  if(measured&&(i.quantity!==1||i.expected.priceMinor!==measured.amountMinor||i.expected.currency!==measured.currency||
   i.expected.unit!==`${measured.requestedBase} ${measured.baseUnit}`))throw new ServiceError(status);
  return {itemId:i.itemId,quantity:i.quantity,expected:{title:trimmedText(i.expected.title,120,status),unit:trimmedText(i.expected.unit,40,status),priceMinor:i.expected.priceMinor,currency:i.expected.currency},
   ...(measured===undefined?{}:{measuredQuantity:measured})};
 });
 const measured=items.some(i=>i.measuredQuantity!==undefined);
 if(measured&&(items.length!==1||handoverMethod!=='pickup'||hasCoupon||
  paymentMode==='cash'||paymentMode==='mixed'||riskConfirmed!==undefined||hasDest||hasSource||savedAddressId!==undefined||
  (pickupSelection===undefined)===(centralPickup===undefined))||centralPickup&&!measured)throw new ServiceError(status);
 const total=items.reduce((sum,i)=>sum+i.quantity*i.expected.priceMinor,0);
 if(new Set(items.map(i=>i.itemId)).size!==items.length||items.some(i=>i.expected.currency!==items[0]!.expected.currency)||
  !Number.isSafeInteger(total)||(typeof walletMinor==='number'&&walletMinor>=total)||(handoverMethod==='delivery'&&total===0))throw new ServiceError(status);
 return {
  requestId:value.requestId.toLowerCase(),
  storeId:value.storeId,
  ...(campaignId===undefined?{}:{campaignId:campaignId as number}),
  items:items.sort((a,b)=>a.itemId-b.itemId),
  ...(handoverMethod===undefined?{}:{handoverMethod:handoverMethod as HandoverMethod}),
  ...(hasSource?{deliverySource:deliverySource as DeliverySource}:{}),
  ...(deliveryDestination===undefined?{}:{deliveryDestination}),
  ...(savedAddressId===undefined?{}:{savedAddressId:savedAddressId as number}),
  ...(pickupSelection===undefined?{}:{pickupSelection}),
  ...(centralPickup===undefined?{}:{centralPickup}),
  ...(couponCode===undefined?{}:{couponCode}),
  ...(paymentMode===undefined?{}:{paymentMode}),
  ...(walletMinor===undefined?{}:{walletMinor:walletMinor as number}),
  ...(riskConfirmed===undefined?{}:{riskConfirmed}),
 };
}

import type { Checkout,OrderPage,OrderPageFilter } from '../contracts';

export function reviewedOrder(value:unknown,body:Checkout):Order{
 const order=customerOrder(value);
 if(order.handoverMethod!==body.handoverMethod)throw new ServiceError(503);
 if((body.pickupSelection===undefined)!==(order.pickupLocation===undefined)||
    body.pickupSelection&&order.pickupLocation&&(body.pickupSelection.branchId!==order.pickupLocation.branchId||
      body.pickupSelection.revision!==order.pickupLocation.revision))throw new ServiceError(503);
 if((body.centralPickup===undefined)!==(order.centralPickup===undefined)||
    body.centralPickup&&order.centralPickup&&(body.centralPickup.name!==order.centralPickup.name||
      body.centralPickup.city!==order.centralPickup.city||body.centralPickup.address!==order.centralPickup.address))throw new ServiceError(503);
 if(body.paymentMode==='cash'&&!['cash_due','cash_collected','cash_handed_over','settled'].includes(order.paymentStatus??'')&&
    !(order.paymentStatus==='unpaid'&&(order.status==='cancelled'||order.status==='rejected')))throw new ServiceError(503);
 if(body.paymentMode==='mixed'&&(!order.paymentSplit||order.paymentSplit.walletMinor!==body.walletMinor))throw new ServiceError(503);
 if(body.paymentMode!=='mixed'&&order.paymentSplit)throw new ServiceError(503);
 if(body.paymentMode!=='cash'&&body.paymentMode!=='mixed'&&['cash_due','cash_collected','cash_handed_over'].includes(order.paymentStatus!))throw new ServiceError(503);
 const expectedCoupon=body.couponCode?.trim().toUpperCase();
 if((expectedCoupon===undefined)!==(order.appliedCoupon===undefined)||
    (expectedCoupon!==undefined&&expectedCoupon!==order.appliedCoupon?.code))throw new ServiceError(503);
 const expectedSource=body.deliverySource??(body.handoverMethod==='delivery'?'store':undefined);
 if(order.deliverySource!==expectedSource)throw new ServiceError(503);
 if((body.deliveryDestination===undefined)!==(order.deliveryDestination===undefined))throw new ServiceError(503);
 if(body.deliveryDestination&&order.deliveryDestination&&(
  order.deliveryDestination.serviceAreaId!==body.deliveryDestination.serviceAreaId||
  order.deliveryDestination.address!==body.deliveryDestination.address||
  order.deliveryDestination.recipientName!==body.deliveryDestination.recipientName||
  order.deliveryDestination.latitude!==body.deliveryDestination.latitude||
  order.deliveryDestination.longitude!==body.deliveryDestination.longitude
 ))throw new ServiceError(503);
 if(order.storeId!==body.storeId||order.items.length!==body.items.length||order.items.some(line=>{
  const item=body.items.find(i=>i.itemId===line.itemId);
  return !item?.expected||item.quantity!==line.quantity||item.expected.currency!==order.currency||
   item.expected.title!==line.title||item.expected.unit!==line.unit||item.expected.priceMinor!==line.unitPriceMinor||
   !sameMeasuredQuantity(item.measuredQuantity===undefined?undefined:parseMeasuredQuantity(item.measuredQuantity),
    line.measuredQuantity===undefined?undefined:parseMeasuredQuantity(line.measuredQuantity));
 }))throw new ServiceError(503);
 return order;
}

export function parseOrderPage(value:unknown,state:OrderPageFilter,before:number|undefined,parse:(value:unknown)=>Order):OrderPage {
 if(!record(value)||Object.keys(value).length!==2||typeof value.more!=='boolean')throw new ServiceError(503);
 const items=parseOrders(value.items,parse);
 if(items.length>20||(value.more&&items.length!==20))throw new ServiceError(503);
 let previous=before;
 for(const order of items){
  const active=order.status==='pending'||order.status==='accepted'||order.status==='ready';
  if((previous!==undefined&&order.id>=previous)||(state==='pending'&&order.status!=='pending')||(state==='active'&&!active)||(state==='past'&&active)||
     (state==='follow_up'&&!(order.afterDeliveryReview?.acknowledgedAt===null||order.returnedItems?.some(row=>row.inspectedAt===null))))throw new ServiceError(503);
  previous=order.id;
 }
 return {items,more:value.more};
}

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
export function parseOperatorPlatformAnalytics(value:unknown,days:StorePerformanceDays):import('../contracts').OperatorPlatformAnalytics {
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==7||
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
 return value as unknown as import('../contracts').OperatorPlatformAnalytics;
}

export function parseStoreStockPriorities(value:unknown,id:number,days:StorePerformanceDays):import('../contracts').StoreStockPriorities {
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==2||!Array.isArray(value.priorities)||value.priorities.length>5)
  throw new ServiceError(503);
 const performance=parseStorePerformance(value.performance,id,days);
 const seen=new Set<number>();
 let previous:{attention:string;orderCount:number;stockQty:number;itemId:number}|undefined;
 const priorities=value.priorities.map(row=>{
  if(!record(row)||Array.isArray(row)||Object.keys(row).length!==6||!storeId(row.itemId)||seen.has(row.itemId)||
   !nonnegativeMinor(row.stockQty)||row.stockQty>3||!storeId(row.orderCount)||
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
