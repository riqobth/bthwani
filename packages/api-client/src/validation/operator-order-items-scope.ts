// Check the response envelope before decoding individual item snapshots.
export function validOperatorOrderItemsScope(value:unknown,id:number):value is {orderId:number;items:unknown[]}{
 if(!Number.isSafeInteger(id)||id<1||typeof value!=='object'||value===null||Array.isArray(value))return false;
 const data=value as Record<string,unknown>;
 return Object.keys(data).length===2&&data.orderId===id&&Array.isArray(data.items)&&
  data.items.length>=1&&data.items.length<=50;
}
