import type {Order} from '@bthwani/api-client';

export function canWithdrawPlatformDelivery(order:Pick<Order,'handoverMethod'|'deliverySource'|'deliveryStatus'>){
 return order.handoverMethod==='delivery'&&order.deliverySource==='bthwani'&&order.deliveryStatus==='offered';
}

// Derive only milestones established by the order and custody states.
export function customerOrderMilestones(order:Pick<Order,'status'|'handoverMethod'|'deliveryStatus'>){
 if(order.status==='cancelled'||order.status==='rejected'||order.deliveryStatus==='returned'||!order.handoverMethod)return [];
 const delivery=order.handoverMethod==='delivery';
 const labels=delivery
  ?['قبول المتجر','تجهيز الطلب','استلام الكابتن','الطلب في الطريق','التسليم']
  :['قبول المتجر','تجهيز الطلب','الاستلام من المتجر'];
 const current=order.status==='pending'?0:order.status==='accepted'?1:
  order.status==='completed'?labels.length:delivery&&order.deliveryStatus==='picked_up'?3:2;
 return labels.map((label,index)=>({label,state:index<current?'done' as const:
  index===current?'current' as const:'upcoming' as const}));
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
