import type {components} from '../generated/api.generated';
import {ServiceError} from '../service-error';
import {parseOrderLineItem} from './commerce';
import {validOperatorOrderItemsScope} from './operator-order-items-scope';

export type OperatorOrderItems=components['schemas']['OperatorOrderItems'];
export function parseOperatorOrderItems(data:unknown,id:number):OperatorOrderItems{
 if(!validOperatorOrderItemsScope(data,id))throw new ServiceError(503);
 const items=data.items.map(parseOrderLineItem);
 if(items.some((item,i)=>i>0&&item.itemId<=(items[i-1]?.itemId??0)))throw new ServiceError(503);
 return {orderId:id,items};
}
