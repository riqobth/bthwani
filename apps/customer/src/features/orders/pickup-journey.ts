import type {Order} from '@bthwani/api-client';

export function canReviewPickupReplacement(order:Pick<Order,'status'|'handoverMethod'>){
 return order.status==='cancelled'&&order.handoverMethod==='delivery';
}
export function canRequestPickupReplacement(order:Pick<Order,'status'|'handoverMethod'>){
 return ['pending','accepted','ready'].includes(order.status)&&order.handoverMethod==='delivery';
}
