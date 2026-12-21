// Validate an optional Operator-only filter and reject cross-order responses.
export function validSupportOrderFilter(operator:boolean,orderId:number|undefined):boolean {
 return orderId===undefined||(operator&&Number.isSafeInteger(orderId)&&orderId>0);
}
export function supportOrderMatches(items:readonly {orderId:number}[],orderId:number|undefined):boolean {
 return orderId===undefined||items.every(item=>item.orderId===orderId);
}
