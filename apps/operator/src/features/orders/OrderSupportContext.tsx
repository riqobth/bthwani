import {useEffect,useState} from 'react';
import {Alert,Button,Card,Space,Tag,Typography} from 'antd';
import {ServiceError,type productClient,type Session,type SupportCaseList} from '@bthwani/api-client';

type Props={client:ReturnType<typeof productClient>;session:Session;orderId:number;
 onOpenCase:(id:number)=>void;onUnauthorized:()=>void};

export function OrderSupportContext({client,session,orderId,onOpenCase,onUnauthorized}:Props){
 const [page,setPage]=useState<SupportCaseList>();
 const [failure,setFailure]=useState<'denied'|'error'>();
 const [cursors,setCursors]=useState<number[]>([]);
 const [attempt,setAttempt]=useState(0);
 const before=cursors.at(-1);
 useEffect(()=>{
  void attempt;
  let active=true;
  setPage(undefined);setFailure(undefined);
  void client.supportCases(session,true,before,'all',orderId).then(result=>{
   if(active)setPage(result);
  },err=>{
   if(!active)return;
   if(err instanceof ServiceError&&err.status===401){onUnauthorized();return}
   setFailure(err instanceof ServiceError&&[403,404].includes(err.status)?'denied':'error');
  });
  return ()=>{active=false};
 },[client,session,orderId,before,attempt,onUnauthorized]);
 return <Card role="region" aria-label="حالات دعم الطلب" size="small" title="حالات دعم الطلب">
  {failure==='denied'?<Alert type="warning" title="لا تتوفر صلاحية قراءة حالات الدعم."/>:
   failure==='error'?<Alert type="warning" title="تعذر تحميل حالات الدعم."
    action={<Button size="small" onClick={()=>setAttempt(n=>n+1)}>إعادة المحاولة</Button>}/>:
   !page?<Typography.Text role="status">جارٍ التحميل…</Typography.Text>:
   !page.items.length?<Typography.Text type="secondary">لا توجد حالات دعم لهذا الطلب.</Typography.Text>:
   <Space orientation="vertical" style={{width:'100%'}}>
    {page.items.map(c=><Button key={c.id} block onClick={()=>onOpenCase(c.id)}>
     {c.subject} <Tag color={c.state==='open'?'warning':'success'}>{c.state==='open'?'مفتوحة':'محلولة'}</Tag>
    </Button>)}
   </Space>}
  {cursors.length>0||page?.more?<Space style={{marginTop:8}}>
   <Button size="small" disabled={!cursors.length||!page} onClick={()=>setCursors(v=>v.slice(0,-1))}>السابق</Button>
   <Button size="small" disabled={!page?.more} onClick={()=>{const last=page?.items.at(-1);if(last)setCursors(v=>[...v,last.latestMessageId])}}>التالي</Button>
  </Space>:null}
 </Card>;
}
