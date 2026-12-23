import type {OrderLineItem} from '@bthwani/api-client';

export function orderPackLabel(measurement:OrderLineItem['packMeasurement'],quantity:number):string|undefined{
 if(!measurement||!Number.isSafeInteger(quantity)||quantity<1)return undefined;
 const unit=measurement.kind==='mass'?'غ':measurement.kind==='volume'?'مل':'مم';
 const total=BigInt(measurement.baseAmount)*BigInt(quantity);
 return `إجمالي القياس ${total} ${unit}`;
}
