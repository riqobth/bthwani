import { ServiceError } from '../service-error';
import { parsePickupLocation, parsePickupSelection } from './branches';
import type { AfterDeliveryReview,AfterDeliveryReason,ReturnInspection,ReturnCondition,DeliveryDestinationInput,DeliverySource,HandoverMethod,Order,OrderDeliveryDestination,OrderLineItem,ReviewedCheckout } from '../contracts';
import { record,storeId,nonnegativeMinor,trimmedText,isNonNilUuid } from './primitives';

const orderStatuses=new Set(['pending','accepted','ready','completed','cancelled','rejected']);
function parseOrderLineItem(value:unknown):OrderLineItem{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==6||
  !storeId(value.itemId)||!nonnegativeMinor(value.unitPriceMinor)||!nonnegativeMinor(value.lineTotalMinor)||
  typeof value.quantity!=='number'||!Number.isInteger(value.quantity)||value.quantity<1||value.quantity>10000)throw new ServiceError(503);
 return {
  itemId:value.itemId,
  title:trimmedText(value.title,120,503),
  unit:trimmedText(value.unit,40,503),
  unitPriceMinor:value.unitPriceMinor,
  quantity:value.quantity,
  lineTotalMinor:value.lineTotalMinor
 };
}
export function parseOrderDeliveryDestination(value:unknown):OrderDeliveryDestination{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==5||!storeId(value.serviceAreaId))throw new ServiceError(503);
 return {
  serviceAreaId:value.serviceAreaId,
  cityName:trimmedText(value.cityName,100,503),
  serviceAreaName:trimmedText(value.serviceAreaName,100,503),
  address:trimmedText(value.address,240,503),
  recipientName:trimmedText(value.recipientName,100,503),
 };
}

function parseDeliveryDestinationInput(value:unknown,status:number):DeliveryDestinationInput{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==3||!storeId(value.serviceAreaId))throw new ServiceError(status);
 return {
  serviceAreaId:value.serviceAreaId,
  address:trimmedText(value.address,240,status),
  recipientName:trimmedText(value.recipientName,100,status),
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

export function parseOrder(value:unknown):Order{
 if(!record(value)||Array.isArray(value))throw new ServiceError(503);
 const delivery=value.deliveryStatus;
 if(delivery!==undefined&&(
  typeof delivery!=='string'||!['offered','assigned','authorized','picked_up','delivered','expired'].includes(delivery)||
  value.status!==(delivery==='delivered'?'completed':'ready')
 ))throw new ServiceError(503);
 const payment=value.paymentStatus;
 if(payment!==undefined&&(typeof payment!=='string'||!['unpaid','held','released','settled','not_required'].includes(payment)))throw new ServiceError(503);
 const handoverMethod=value.handoverMethod;
 const deliverySource=value.deliverySource;
 if(deliverySource!==undefined&&deliverySource!=='bthwani'&&deliverySource!=='store')throw new ServiceError(503);
 if(handoverMethod!==undefined&&(handoverMethod!=='pickup'&&handoverMethod!=='delivery'))throw new ServiceError(503);
 if(handoverMethod!=='delivery'&&deliverySource!==undefined)throw new ServiceError(503);
 const hasDestination=value.deliveryDestination!==undefined;
 if(hasDestination&&handoverMethod!=='delivery')throw new ServiceError(503);
 if(handoverMethod==='delivery'&&!hasDestination)throw new ServiceError(503);
 const deliveryDestination=hasDestination?parseOrderDeliveryDestination(value.deliveryDestination):undefined;
 const pickupLocation=value.pickupLocation===undefined?undefined:parsePickupLocation(value.pickupLocation);
 if(pickupLocation&&handoverMethod!=='pickup')throw new ServiceError(503);

 const review=value.afterDeliveryReview===undefined?undefined:parseAfterDeliveryReview(value.afterDeliveryReview);
 if(review&&(value.status!=='completed'||review.orderId!==value.id))throw new ServiceError(503);
 if(Object.keys(value).length!==7+Number(review!==undefined)+Number(value.returnedItems!==undefined)+Number(delivery!==undefined)+Number(payment!==undefined)+Number(handoverMethod!==undefined)+Number(hasDestination)+Number(deliverySource!==undefined)+Number(pickupLocation!==undefined)||
  !storeId(value.id)||!storeId(value.storeId)||!nonnegativeMinor(value.totalMinor)||
  typeof value.status!=='string'||!orderStatuses.has(value.status)||
  typeof value.currency!=='string'||!/^[A-Z]{3}$/.test(value.currency)||
  typeof value.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(value.revision)||
  !Array.isArray(value.items))throw new ServiceError(503);
 if(payment!==undefined&&((payment==='not_required')!==(value.totalMinor===0)))throw new ServiceError(503);
 if(value.totalMinor===0&&(delivery!==undefined||handoverMethod==='delivery'))throw new ServiceError(503);
 const lines=value.items.map(parseOrderLineItem);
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
  status:value.status as Order['status'],
  ...(payment===undefined?{}:{paymentStatus:payment as NonNullable<Order['paymentStatus']>}),
  ...(delivery===undefined?{}:{deliveryStatus:delivery as NonNullable<Order['deliveryStatus']>}),
  ...(handoverMethod===undefined?{}:{handoverMethod:handoverMethod as HandoverMethod}),
  ...(handoverMethod==='delivery'?{deliverySource:(deliverySource??'store') as DeliverySource}:{}),
  ...(deliveryDestination===undefined?{}:{deliveryDestination}),
  ...(pickupLocation===undefined?{}:{pickupLocation}),
  ...(review===undefined?{}:{afterDeliveryReview:review}),
  ...(returnedItems===undefined?{}:{returnedItems}),
  currency:value.currency,
  totalMinor:value.totalMinor,
  revision:value.revision,
  items:lines
 };
}
export function customerOrder(value:unknown){
 const order=parseOrder(value);
 if(!order.paymentStatus||!order.items.length||new Set(order.items.map(i=>i.itemId)).size!==order.items.length||
    order.items.some(i=>i.unitPriceMinor*i.quantity!==i.lineTotalMinor)||
    order.items.reduce((sum,i)=>sum+i.lineTotalMinor,0)!==order.totalMinor)throw new ServiceError(503);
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
 const pickupSelection=value.pickupSelection===undefined?undefined:parsePickupSelection(value.pickupSelection,status);
 const hasSource=value.deliverySource!==undefined;
 const deliverySource=value.deliverySource;
 if(hasSource&&deliverySource!=='bthwani'&&deliverySource!=='store')throw new ServiceError(status);
 if(value.handoverMethod!=='delivery'&&hasSource)throw new ServiceError(status);
 if(Object.keys(value).length!==3+Number(hasHandover)+Number(hasDest)+Number(hasSource)+Number(pickupSelection!==undefined))throw new ServiceError(status);
 const handoverMethod=value.handoverMethod;
 if(hasHandover&&handoverMethod!=='pickup'&&handoverMethod!=='delivery')throw new ServiceError(status);
 if(pickupSelection&&handoverMethod!=='pickup')throw new ServiceError(status);
 if(hasDest&&handoverMethod!=='delivery')throw new ServiceError(status);
 if(handoverMethod==='delivery'&&!hasDest)throw new ServiceError(status);
 const deliveryDestination=hasDest?parseDeliveryDestinationInput(value.deliveryDestination,status):undefined;
 const items:ReviewedCheckout['items']=value.items.map((i:unknown)=>{
  if(!record(i)||Array.isArray(i)||Object.keys(i).length!==3||!storeId(i.itemId)||
   typeof i.quantity!=='number'||!Number.isInteger(i.quantity)||i.quantity<1||i.quantity>10000||
   !record(i.expected)||Array.isArray(i.expected)||Object.keys(i.expected).length!==4||
   !nonnegativeMinor(i.expected.priceMinor)||typeof i.expected.currency!=='string'||!/^[A-Z]{3}$/.test(i.expected.currency))throw new ServiceError(status);
  return {itemId:i.itemId,quantity:i.quantity,expected:{title:trimmedText(i.expected.title,120,status),unit:trimmedText(i.expected.unit,40,status),priceMinor:i.expected.priceMinor,currency:i.expected.currency}};
 });
 const total=items.reduce((sum,i)=>sum+i.quantity*i.expected.priceMinor,0);
 if(new Set(items.map(i=>i.itemId)).size!==items.length||items.some(i=>i.expected.currency!==items[0]!.expected.currency)||
  !Number.isSafeInteger(total)||(handoverMethod==='delivery'&&total===0))throw new ServiceError(status);
 return {
  requestId:value.requestId.toLowerCase(),
  storeId:value.storeId,
  items:items.sort((a,b)=>a.itemId-b.itemId),
  ...(handoverMethod===undefined?{}:{handoverMethod:handoverMethod as HandoverMethod}),
  ...(hasSource?{deliverySource:deliverySource as DeliverySource}:{}),
  ...(deliveryDestination===undefined?{}:{deliveryDestination}),
  ...(pickupSelection===undefined?{}:{pickupSelection}),
 };
}
