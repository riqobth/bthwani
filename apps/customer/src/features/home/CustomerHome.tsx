import { Market } from '../discovery/Market';
import { ItemTitle, Body, Stack } from '@bthwani/ui-expo/components';
import { type Order, type WalletBalance, type ReviewedCheckout } from '@bthwani/api-client';
import { DeliveryBoard } from '@bthwani/ui-expo/delivery-board';

import { CustomerOrder } from '../orders/CustomerOrder';

type Account={orders:Order[];wallet:WalletBalance[];attempt:ReviewedCheckout|null};
export default function Customer(){
 return <DeliveryBoard<Account> role="customer" title="المتاجر" subtitle="اختر منتجاتك وتابع طلبك حتى الاستلام." empty="لا توجد طلبات بعد."
  market={(api,scope,busy,commit,rows)=><Market pending={scope?rows?.[0]?.attempt??null:null} api={api} scope={scope} busy={busy} commit={commit}/>}
  load={async(client,session)=>{
   const [orders,wallet,attempt]=await Promise.all([client.customerOrders(session),client.wallet(session),client.activeCheckoutAttempt(session)]);
   return [{orders,wallet,attempt}];
  }}
  render={(rows,send,busy,commit)=>rows.map(({orders,wallet})=><Stack key="account" gap="3">
   <ItemTitle align="right">طلباتي</ItemTitle>
   {wallet.map(w=><Body key={w.accountId} align="right">الرصيد المتاح {w.balanceMinor} {w.currency}</Body>)}
   {!orders.length?<Body align="right">لا توجد طلبات بعد.</Body>:null}
   {orders.slice().reverse().map(order=>
    <CustomerOrder key={order.id+':'+order.revision+':'+order.paymentStatus} order={order} send={send} busy={busy} commit={commit}/>)}
  </Stack>)}/>;
}
