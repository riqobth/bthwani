import type {Order,ReturnInspectionInput} from '@bthwani/api-client';

export function matchesReturnInspection(order:Order|undefined,itemId:number,input:ReturnInspectionInput):boolean{
 const row=order?.returnedItems?.find(item=>item.itemId===itemId&&item.orderId===order.id);
 const line=order?.items.find(item=>item.itemId===itemId);
 if(!row||!line)return false;
 const measured=line.measuredQuantity;
 if(input.measurement&&(!measured||measured.kind!==input.measurement.kind||
  measured.requestedBase!==input.measurement.receivedBase||row.quantity!==1))return false;
 if(measured&&!input.measurement)return false;
 return input.action==='receive'?row.quantity===(input.measurement?1:input.quantity):row.condition===input.condition;
}
