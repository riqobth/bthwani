import {useEffect,useState} from 'react';
import {Alert,Button,Space,Typography} from 'antd';
import {formatProductDateTime} from '@bthwani/ui/shared/product-date-time';
import {ServiceError,type productClient,type Session,type SupportResponsibilityQueue} from '@bthwani/api-client';

export function ResponsibilityQueue({client,session,onOpenCase,onUnauthorized}:{
 client:ReturnType<typeof productClient>;session:Session;onOpenCase:(id:number)=>void;onUnauthorized:()=>void;
}){
 const [page,setPage]=useState<SupportResponsibilityQueue|null>();
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0);
 const [error,setError]=useState('');
 // biome-ignore lint/correctness/useExhaustiveDependencies: version requests a fresh queue read.
 useEffect(()=>{
  let live=true;setPage(undefined);setError('');
  void client.supportResponsibilityQueue(session,before).then(p=>{if(live)setPage(p)}).catch(e=>{
   if(!live)return;
   if(e instanceof ServiceError&&e.status===403){setPage(null);return}
   if(e instanceof ServiceError&&e.status===401){onUnauthorized();return}
   setError('تعذّر تحميل إحالات المراجعة المالية.');
  });
  return ()=>{live=false};
 },[client,session,before,version,onUnauthorized]);
 if(page===null)return null;
 if(error)return <Alert type="error" title={error} action={<Button onClick={()=>setVersion(v=>v+1)}>إعادة القراءة</Button>}/>;
 if(!page)return null;
 return <section aria-label="إحالات المراجعة المالية">
  <Typography.Title level={4}>إحالات المراجعة المالية</Typography.Title>
  <Space orientation="vertical" size="small" style={{width:'100%'}}>
   <Typography.Text type="secondary">إحالات داخلية للمراجعة فقط. لا تنشئ هذه القائمة قيودًا مالية.</Typography.Text>
   <Button onClick={()=>setVersion(v=>v+1)}>تحديث الإحالات</Button>
   {page.items.length===0?<Typography.Text type="secondary">لا توجد إحالات حالية.</Typography.Text>:
    page.items.map(r=><Space key={r.id} wrap>
     <Button onClick={()=>onOpenCase(r.caseId)}>فتح الحالة #{r.caseId}</Button>
     <Typography.Text type="secondary">طلب <bdi>#{r.orderId}</bdi> · {formatProductDateTime(r.createdAt)}</Typography.Text>
    </Space>)}
   {back.length>0?<Button onClick={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الصفحة السابقة</Button>:null}
   {page.more?<Button onClick={()=>{setBack(v=>[...v,before]);setBefore(page.items.at(-1)?.id)}}>إحالات أقدم</Button>:null}
  </Space>
 </section>;
}
