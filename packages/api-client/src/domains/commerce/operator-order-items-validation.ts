import type {components} from '../../generated/api.generated.ts';
import {ServiceError} from '../../service-error';
import {parseOrderLineItem} from './commerce-validation';
import {record,storeId} from '../../validation/primitives';

type OperatorOrderItems=components['schemas']['OperatorOrderItems'];
export function parseOperatorOrderItems(data:unknown,id:number):OperatorOrderItems{
 if(!storeId(id)||!record(data)||Array.isArray(data)||Object.keys(data).length!==2||
  data.orderId!==id||!Array.isArray(data.items)||data.items.length<1||data.items.length>50)throw new ServiceError(503);
 const items=data.items.map(parseOrderLineItem);
 if(items.some((item,i)=>i>0&&item.itemId<=(items[i-1]?.itemId??0)))throw new ServiceError(503);
 return {orderId:id,items};
}
