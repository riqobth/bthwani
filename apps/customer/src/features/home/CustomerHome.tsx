import { Market } from '../discovery/Market';
import { useCartDraftBook } from '../discovery/useCartDraftBook';
import { ItemTitle, Body, Stack } from '@bthwani/ui-expo/components';
import type { Order, WalletBalance, ReviewedCheckout, Session } from '@bthwani/api-client';
import { DeliveryBoard, type Client } from '@bthwani/ui-expo/delivery-board';

import { CustomerOrder } from '../orders/CustomerOrder';

type Account={orders:Order[];wallet:WalletBalance[];attempts:ReviewedCheckout[];journey:Awaited<ReturnType<Client['checkoutJourney']>>};
async function loadCustomer(client:Client,session:Session):Promise<Account[]>{
 const [orders,wallet,attempts,journey]=await Promise.all([client.customerOrders(session),client.wallet(session),client.listCheckoutAttempts(session),client.checkoutJourney(session)]);
 return [{orders,wallet,attempts,journey}];
}
export default function Customer(){
 const draftBook=useCartDraftBook();
 // biome-ignore lint/a11y/useValidAriaRole: DeliveryBoard role is an app domain prop, not an ARIA role
 return <DeliveryBoard<Account> role="customer" title="المتاجر" subtitle="اختر منتجاتك وتابع طلبك حتى الاستلام." empty="لا توجد طلبات بعد."
  market={(api,scope,busy,commit,rows,draftOwner,canEditDraft)=><Market pending={scope?rows?.[0]?.attempts??[]:[]} journey={scope?rows?.[0]?.journey??null:null} api={api} scope={scope} busy={busy} commit={commit} owner={draftOwner} canEditDraft={canEditDraft} draftBook={draftBook}/>}
  load={loadCustomer} onLogout={draftBook.forget}
  render={(rows,send,busy,commit)=>rows.map(({orders,wallet})=>{
   return <Stack key="account" gap="md">
    <ItemTitle align="right">طلباتي</ItemTitle>
    {wallet.map(w=><Body key={w.accountId} align="right">الرصيد المتاح {w.balanceMinor} {w.currency}</Body>)}
    {!orders.length?<Body align="right">لا توجد طلبات بعد.</Body>:null}
    {orders.slice().reverse().map(order=>
     <CustomerOrder key={order.id+':'+order.revision+':'+order.paymentStatus} order={order} send={send} busy={busy} commit={commit}/>)}
   </Stack>;
  })}/>;
}
