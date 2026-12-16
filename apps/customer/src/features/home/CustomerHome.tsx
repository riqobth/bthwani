import { useState } from 'react';
import { Market } from '../discovery/Market';
import type { CartDrafts } from '../discovery/cart';
import { ItemTitle, Body, Stack } from '@bthwani/ui-expo/components';
import type { Order, PublishedStore, WalletBalance, ReviewedCheckout, Session } from '@bthwani/api-client';
import { DeliveryBoard, type Client } from '@bthwani/ui-expo/delivery-board';

import { CustomerOrder } from '../orders/CustomerOrder';

type Account={orders:Order[];wallet:WalletBalance[];attempt:ReviewedCheckout|null;stores:PublishedStore[]};
async function loadCustomer(client:Client,session:Session):Promise<Account[]>{
 const [orders,wallet,attempt,stores]=await Promise.all([client.customerOrders(session),client.wallet(session),client.activeCheckoutAttempt(session),client.marketplace()]);
 return [{orders,wallet,attempt,stores}];
}
export default function Customer(){
 const [drafts,setDrafts]=useState<CartDrafts>({owner:undefined,stores:{}});
 // biome-ignore lint/a11y/useValidAriaRole: DeliveryBoard role is an app domain prop, not an ARIA role
 return <DeliveryBoard<Account> role="customer" title="المتاجر" subtitle="اختر منتجاتك وتابع طلبك حتى الاستلام." empty="لا توجد طلبات بعد."
  market={(api,scope,busy,commit,rows,draftOwner,canEditDraft)=><Market pending={scope?rows?.[0]?.attempt??null:null} api={api} scope={scope} busy={busy} commit={commit} owner={draftOwner} canEditDraft={canEditDraft} drafts={drafts} setDrafts={setDrafts}/>}
  load={loadCustomer}
  render={(rows,send,busy,commit)=>rows.map(({orders,wallet,stores})=>{
   const deliveryByStore=new Map(stores.map(s=>[s.id,s.deliveryEnabled]));
   return <Stack key="account" gap="md">
    <ItemTitle align="right">طلباتي</ItemTitle>
    {wallet.map(w=><Body key={w.accountId} align="right">الرصيد المتاح {w.balanceMinor} {w.currency}</Body>)}
    {!orders.length?<Body align="right">لا توجد طلبات بعد.</Body>:null}
    {orders.slice().reverse().map(order=>
     <CustomerOrder key={order.id+':'+order.revision+':'+order.paymentStatus} order={order} deliveryEnabled={deliveryByStore.get(order.storeId)} send={send} busy={busy} commit={commit}/>)}
   </Stack>;
  })}/>;
}
