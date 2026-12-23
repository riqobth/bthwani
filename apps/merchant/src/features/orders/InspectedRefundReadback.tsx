import {useCallback,useEffect,useRef,useState} from 'react';
import {formatMoney,ServiceError,type Order,type Session,type productClient} from '@bthwani/api-client';
import {Badge,Body,Button,Stack} from '@bthwani/ui-expo/components';

type Client=ReturnType<typeof productClient>;
type Receipt=Awaited<ReturnType<Client['merchantInspectedWalletRefund']>>;

export function InspectedRefundReadback({client,session,order}:{client:Client;session:Session;order:Order}){
 return <Stack gap="xs">{order.items.map(item=><ItemRefundReadback key={item.itemId}
  client={client} session={session} order={order} item={item}/>)}</Stack>;
}

function ItemRefundReadback({client,session,order,item}:{client:Client;session:Session;order:Order;item:Order['items'][number]}){
 const returned=order.returnedItems?.find(row=>row.itemId===item.itemId);
 const eligible=!!returned?.inspectedAt&&returned.quantity>0&&returned.quantity<=item.quantity;
 const partial=!!returned&&(returned.quantity<item.quantity||item.lineTotalMinor<order.totalMinor);
 const [receipt,setReceipt]=useState<Receipt>();
 const [failed,setFailed]=useState(false),[loading,setLoading]=useState(false);
 const generation=useRef(0);
 const itemId=item.itemId;
 const load=useCallback(async()=>{
  if(!eligible||itemId===undefined)return;
  const current=++generation.current;
  setLoading(true);setFailed(false);setReceipt(undefined);
  try{
   const next=partial?await client.merchantPartialInspectedWalletRefund(session,order.id,itemId):
    await client.merchantInspectedWalletRefund(session,order.id,itemId);
   if(current===generation.current)setReceipt(next);
  }catch(error){
   if(current===generation.current&&!(error instanceof ServiceError&&error.status===404))setFailed(true);
  }finally{if(current===generation.current)setLoading(false);}
 },[client,session,order.id,itemId,eligible,partial]);
 useEffect(()=>{void load();return ()=>{generation.current++;};},[load]);
 if(!eligible)return null;
 return <Stack gap="xs">
  <Body emphasis="strong">الاسترداد إلى الرصيد الداخلي</Body>
  {loading?<Body role="status">جارٍ قراءة سجل الاسترداد…</Body>:
   receipt?<><Badge tone="success">مسجّل</Badge>
    <Body>{item?.title} · الكمية المرتجعة {returned?.quantity} من {item?.quantity}</Body>
    <Body>المبلغ {formatMoney(receipt.amountMinor,receipt.currency)}</Body>
    <Body color="muted">مرجع القيد {receipt.refundEntryId}</Body>
    <Body color="muted">قيد داخلي تجريبي دون تحويل خارجي.</Body>
   </>:failed?<Body role="alert">تعذّر قراءة سجل الاسترداد.</Body>:
    <Body color="muted">لا يوجد استرداد مسجّل لهذا البند حتى الآن.</Body>}
  <Button variant="secondary" disabled={loading} onPress={()=>void load()}>تحديث سجل الاسترداد</Button>
 </Stack>;
}
