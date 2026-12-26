import {deliveryCodePayload} from '@bthwani/api-client';
import {QR} from '@bthwani/ui-expo/qr';

export function DeliveryCodeQR({orderId,code}:{orderId:number;code:string}){
 const payload=deliveryCodePayload(orderId,code);
 return payload?<QR payload={payload}/>:null;
}
