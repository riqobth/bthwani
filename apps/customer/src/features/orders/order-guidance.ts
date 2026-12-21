import type {Order} from '@bthwani/api-client';

// Explain only the recorded state. The order screen and server still decide
// which actions are available and validate every commitment.
export function customerOrderGuidance(order:Pick<Order,'status'|'deliveryStatus'|'handoverMethod'|'paymentStatus'>):string|undefined{
 if(order.status==='pending')return 'بانتظار قبول المتجر.';
 if(order.status==='accepted')return 'المتجر يجهز طلبك.';
 if(order.status!=='ready')return undefined;
 switch(order.deliveryStatus){
  case 'offered':return 'تبحث المنصة عن كابتن يقبل المهمة.';
  case 'assigned':return 'قبل الكابتن المهمة، والمتجر يراجع الاستلام.';
  case 'authorized':return 'بانتظار استلام الكابتن من المتجر.';
  case 'picked_up':return 'الطلب في الطريق إليك.';
  case 'expired':return 'انتهى عرض التوصيل. يمكنك مراجعة خيارات التوصيل أدناه.';
  case 'delivered':return undefined;
  default:
   if(order.handoverMethod==='pickup')return 'طلبك جاهز للاستلام من المتجر.';
   if(order.handoverMethod==='delivery'&&['held','cash_due'].includes(order.paymentStatus??''))
    return 'يمكنك طلب التوصيل من الخيارات أدناه.';
   return undefined;
 }
}
