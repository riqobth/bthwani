import type {Order} from '@bthwani/api-client';

export function canWithdrawPlatformDelivery(order:Pick<Order,'handoverMethod'|'deliverySource'|'deliveryStatus'>){
 return order.handoverMethod==='delivery'&&order.deliverySource==='bthwani'&&order.deliveryStatus==='offered';
}

// Explain only the recorded state. The order screen and server still decide
// which actions are available and validate every commitment.
export function customerOrderGuidance(order:Pick<Order,'status'|'deliveryStatus'|'handoverMethod'|'paymentStatus'|'deliverySource'>):string|undefined{
 if(order.status==='pending')return 'بانتظار قبول المتجر.';
 if(order.status==='accepted')return 'المتجر يجهز طلبك.';
 if(order.status!=='ready')return undefined;
 switch(order.deliveryStatus){
  case 'offered':return order.deliverySource==='store'?undefined:'تبحث المنصة عن كابتن يقبل المهمة.';
  case 'assigned':return 'قبل الكابتن المهمة، والمتجر يراجع الاستلام.';
  case 'authorized':return 'بانتظار استلام الكابتن من المتجر.';
  case 'picked_up':return 'الطلب في الطريق إليك.';
  case 'expired':return order.deliverySource==='store'?undefined:'انتهى عرض التوصيل. يمكنك مراجعة خيارات التوصيل أدناه.';
  case 'delivered':return undefined;
  default:
   if(order.handoverMethod==='pickup')return 'طلبك جاهز للاستلام من المتجر.';
   if(order.handoverMethod==='delivery'&&order.deliverySource!=='store'&&['held','cash_due'].includes(order.paymentStatus??''))
    return 'يمكنك طلب التوصيل من الخيارات أدناه.';
   return undefined;
 }
}
