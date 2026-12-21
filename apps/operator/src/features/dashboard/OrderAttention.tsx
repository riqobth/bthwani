import {useEffect,useState} from 'react';
import {Alert,Button,Card,Space,Typography} from 'antd';
import type {productClient,OperatorOrderMonitorRow,Session} from '@bthwani/api-client';

type Client=ReturnType<typeof productClient>;
const session:Session={mode:'browser'};
// This list is a bounded view of recorded expired offers, not a count of all
// delayed orders. Expiration alone does not establish the cause of a delay.
export function OrderAttention({client,onNavigate}:{client:Client;onNavigate:(key:string,id?:number)=>void}){
 const [rows,setRows]=useState<OperatorOrderMonitorRow[]|null>(null);
 const [more,setMore]=useState(false);
 const [failed,setFailed]=useState(false);
 const [attempt,setAttempt]=useState(0);
 useEffect(()=>{
  void attempt;
  let active=true;setRows(null);setFailed(false);
  void client.operatorOrderMonitor(session,{status:'ready',stage:'expired'}).then(page=>{
   if(active){setRows(page.items);setMore(page.more)}
  },()=>{if(active)setFailed(true)});
  return ()=>{active=false};
 },[client,attempt]);
 return <Card title="عروض توصيل منتهية">
  {failed?<Alert type="warning" title="تعذر تحميل عروض التوصيل" action={<Button onClick={()=>setAttempt(n=>n+1)}>إعادة المحاولة</Button>}/>:
   rows===null?<Typography.Text role="status">جارٍ التحميل…</Typography.Text>:
   !rows.length?<Typography.Text type="secondary">لا توجد عروض منتهية للطلبات الجاهزة.</Typography.Text>:
   <Space orientation="vertical" style={{width:'100%'}}>
    <Typography.Text type="secondary">طلبات جاهزة انتهت صلاحية عرض توصيلها.</Typography.Text>
    {rows.slice(0,5).map(row=><Button key={row.id} block onClick={()=>onNavigate('dispatch-monitor',row.id)}>الطلب #{row.id} · {row.storeName}</Button>)}
    {more||rows.length>5?<Button onClick={()=>onNavigate('dispatch-monitor')}>عرض متابعة التوصيل</Button>:null}
   </Space>}
 </Card>;
}
