import { proofPattern } from './fulfillment-validation';

// A QR is only an input convenience. The server still verifies the proof.
export function deliveryCodePayload(orderId:number,code:string):string|null{
 if(!Number.isSafeInteger(orderId)||orderId<1||!proofPattern.test(code))return null;
 return `bthwani:handoff:v1:${orderId}:${code}`;
}
export function scannedDeliveryCode(orderId:number,value:string):string|null{
 if(!Number.isSafeInteger(orderId)||orderId<1)return null;
 const prefix=`bthwani:handoff:v1:${orderId}:`;
 if(!value.startsWith(prefix))return null;
 const code=value.slice(prefix.length);
 return proofPattern.test(code)?code:null;
}
