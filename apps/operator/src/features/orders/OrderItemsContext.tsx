import {orderPackLabel} from '@bthwani/ui/shared/order-measurement';
import {useEffect,useState} from 'react';
import {Alert,Button,Card,List,Space,Typography} from 'antd';
import {ServiceError,formatMoney,type OrderLineItem,type productClient,type Session} from '@bthwani/api-client';

type Props={client:ReturnType<typeof productClient>;session:Session;orderId:number;currency:string;onUnauthorized:()=>void};
export function OrderItemsContext({client,session,orderId,currency,onUnauthorized}:Props){
 const [items,setItems]=useState<OrderLineItem[]>();
 const [failure,setFailure]=useState<'denied'|'missing'|'error'>();
 const [attempt,setAttempt]=useState(0);
 useEffect(()=>{
  void attempt;
  let active=true;
  setItems(undefined);setFailure(undefined);
  void client.operatorOrderItems(session,orderId).then(result=>{
   if(active)setItems(result.items);
  },err=>{
   if(!active)return;
   if(err instanceof ServiceError&&err.status===401){onUnauthorized();return}
   setFailure(err instanceof ServiceError&&err.status===403?'denied':
    err instanceof ServiceError&&err.status===404?'missing':'error');
  });
  return ()=>{active=false};
 },[client,session,orderId,attempt,onUnauthorized]);
 return <Card role="region" aria-label="أصناف الطلب" size="small" title="أصناف الطلب">
  {failure==='denied'?<Alert type="warning" title="لا تتوفر صلاحية قراءة أصناف الطلب."/>:
   failure==='missing'?<Alert type="warning" title="لم يعد الطلب متاحًا."/>:
   failure==='error'?<Alert type="warning" title="تعذر تحميل أصناف الطلب."
    action={<Button size="small" onClick={()=>setAttempt(n=>n+1)}>إعادة المحاولة</Button>}/>:
   !items?<Typography.Text role="status">جارٍ التحميل…</Typography.Text>:
   <List size="small" dataSource={items} renderItem={item=><List.Item>
    <Space orientation="vertical" size={0}>
     <Typography.Text strong>{item.title}</Typography.Text>
     <Typography.Text type="secondary">{item.measuredQuantity?item.measuredQuantity.requestedBase+' '+item.measuredQuantity.baseUnit:item.quantity+' × '+item.unit+' · '+formatMoney(item.unitPriceMinor,currency)}{item.packMeasurement?` · ${orderPackLabel(item.packMeasurement,item.quantity)}`:''}</Typography.Text>
     <Typography.Text>{formatMoney(item.lineTotalMinor,currency)}</Typography.Text>
    </Space>
   </List.Item>}/>}
 </Card>;
}
