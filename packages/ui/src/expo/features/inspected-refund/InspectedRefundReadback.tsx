import {useCallback,useEffect,useRef,useState} from 'react';
import {formatMoney,ServiceError,type Order,type Session,type productClient} from '@bthwani/api-client';
import {Badge,Body,Button,Stack} from '../../components/primitives';
import {matchesRefundLine} from './refund-line';

type Client=ReturnType<typeof productClient>;
type Receipt=Awaited<ReturnType<Client['customerInspectedWalletRefund']>>;

type Props={
 session:Session;
 order:Order;
 readFull:Client['customerInspectedWalletRefund'];
 readPartial:Client['customerPartialInspectedWalletRefund'];
};

export function InspectedRefundReadback(props:Props){
 const {order}=props;
 return <Stack gap="xs">{order.items.map(item=><ItemRefundReadback key={`${order.id}:${item.itemId}`}
  {...props} item={item}/>)}</Stack>;
}

function ItemRefundReadback({readFull,readPartial,session,order,item}:Props&{item:Order['items'][number]}){
 const returned=order.returnedItems?.find(row=>row.itemId===item.itemId);
 const quantity=returned?.inspectedAt?returned.quantity:0;
 const eligible=quantity>0&&quantity<=item.quantity;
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
   const next=partial?await readPartial(session,order.id,itemId):
    await readFull(session,order.id,itemId);
   if(current!==generation.current)return;
   if(matchesRefundLine(next,order.id,order.currency,item,quantity))setReceipt(next);
   else setFailed(true);
  }catch(error){
   if(current===generation.current&&!(error instanceof ServiceError&&error.status===404))setFailed(true);
  }finally{if(current===generation.current)setLoading(false);}
 },[readFull,readPartial,session,order.id,order.currency,item,itemId,quantity,eligible,partial]);
 useEffect(()=>{void load();return ()=>{generation.current++;};},[load]);
 if(!eligible)return null;
 return <Stack gap="xs" testID={`refund-${order.id}-${itemId}`}>
  <Body emphasis="strong">الاسترداد إلى الرصيد الداخلي</Body>
  <Body>{item.title} · الكمية المرتجعة {quantity} من {item.quantity}</Body>
  {loading?<Body role="status">جارٍ قراءة سجل الاسترداد…</Body>:
   receipt?<><Badge tone="success">مسجّل</Badge>
    <Body>المبلغ {formatMoney(receipt.amountMinor,receipt.currency)}</Body>
    <Body color="muted">مرجع القيد {receipt.refundEntryId}</Body>
    <Body color="muted">قيد داخلي تجريبي دون تحويل خارجي.</Body>
   </>:failed?<Body role="alert">تعذّر قراءة سجل الاسترداد.</Body>:
    <Body color="muted">لا يوجد استرداد مسجّل لهذا البند حتى الآن.</Body>}
  <Button aria-label={`تحديث سجل الاسترداد — ${item.title}`} variant="secondary" disabled={loading} onPress={()=>void load()}>تحديث سجل الاسترداد</Button>
 </Stack>;
}
