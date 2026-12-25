import type {Order} from '@bthwani/api-client';

// Guidance explains the recorded state. The existing action controls and
// server transition checks remain responsible for authorizing each action.
export function merchantOrderGuidance(order:Order):string|undefined {
 if(order.afterDeliveryReview&&!order.afterDeliveryReview.acknowledgedAt)return 'بلاغ ما بعد التسليم ينتظر تأكيد الاستلام.';
 if(order.status==='pending')return 'راجع الطلب ثم اختر القبول أو الرفض.';
 if(order.status==='accepted')return 'جهّز الأصناف وسجّل جاهزية الطلب عند الانتهاء.';
 if(order.status!=='ready')return undefined;
 switch(order.deliveryStatus){
  case 'assigned':return 'تحقق من حضور الكابتن قبل السماح بالاستلام.';
  case 'authorized':return 'بانتظار تأكيد الكابتن استلام الطلب.';
  case 'picked_up':return 'الطلب مع الكابتن بانتظار تأكيد العميل.';
  case 'expired':return 'انتهى عرض التوصيل. ينتظر الطلب اختيار العميل.';
  case 'offered':return 'بانتظار قبول كابتن.';
  case 'delivered':return undefined;
  default:return order.handoverMethod==='delivery'?'بانتظار طلب التوصيل من العميل.':
   order.handoverMethod==='pickup'?'تحقق من تسليم الطلب للعميل قبل إكماله.':undefined;
 }
}
