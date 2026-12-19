import type {Order} from '@bthwani/api-client';

export function orderPageByPriority(orders:Order[]){
 const rank=(order:Order)=>{
  if(order.status==='pending')return 0;
  if(order.deliveryStatus==='assigned'||order.deliveryStatus==='authorized')return 1;
  if(order.afterDeliveryReview&&!order.afterDeliveryReview.acknowledgedAt)return 2;
  if(order.status==='accepted')return 3;
  if(order.status==='ready')return 4;
  return 5;
 };
 return [...orders].sort((a,b)=>rank(a)-rank(b)||b.id-a.id);
}
