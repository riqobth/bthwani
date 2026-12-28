import {useEffect,useState} from 'react';
import {Alert,Button,Card,Space,Typography} from 'antd';
import {ServiceError,type Session,type StoreDiscoveryLocation,type productClient} from '@bthwani/api-client';

export function StoreDiscoveryLocationRead({client,session,id}:{client:ReturnType<typeof productClient>;session:Session;id:number}){
 const [attempt,setAttempt]=useState(0);
 const [busy,setBusy]=useState(false);
 const [notice,setNotice]=useState('');
 const [read,setRead]=useState<{client:typeof client;session:Session;id:number;attempt:number;location:StoreDiscoveryLocation|null}>();
 const current=read?.client===client&&read.session===session&&read.id===id&&read.attempt===attempt?read:undefined;
 useEffect(()=>{
  let live=true;
  void client.operatorStoreDiscoveryLocation(session,id).then(location=>{if(live)setRead({client,session,id,attempt,location})},
   ()=>{if(live)setRead({client,session,id,attempt,location:null})});
  return ()=>{live=false};
 },[client,session,id,attempt]);
 async function review(approve:boolean){
  const loc=current?.location;
  if(!loc||busy||loc.pendingLatitude==null||loc.pendingLongitude==null)return;
  setBusy(true);setNotice('');
  try{
   const updated=await client.reviewOperatorStoreDiscoveryLocation(session,id,{revision:loc.revision,approve});
   setRead({client,session,id,attempt,location:updated});
   setNotice(approve?'تم اعتماد الموقع الجديد ونشره.':'تم رفض التعديل وإبقاء الموقع المنشور الحالي.');
  }catch(error){
   setNotice(error instanceof ServiceError&&error.status===409?'تغيّرت حالة الطلب. حدّث الموقع للمراجعة.':'تعذّر إتمام المراجعة الآن.');
  }finally{setBusy(false)}
 }
 const loc=current?.location;
 const hasPending=loc?.pendingLatitude!=null&&loc?.pendingLongitude!=null;
 return <Card size="small" title="موقع المتجر المنشور"><Space orientation="vertical">
  {notice?<Alert type="info" showIcon title={notice}/>:null}
  {!current||loc===undefined?<Typography.Text role="status">جارٍ تحميل الموقع…</Typography.Text>:loc===null?
   <Alert type="warning" title="تعذّر قراءة موقع المتجر المنشور."/>:<>
    <Typography.Text>{loc.city} · {loc.address}</Typography.Text>
    <Typography.Text>{loc.latitude!=null&&loc.longitude!=null?
     `النقطة المنشورة · ${loc.latitude}, ${loc.longitude}`:
     'لا توجد نقطة عامة منشورة.'}</Typography.Text>
    {hasPending?<>
     <Alert type="warning" showIcon title={`طلب تعديل معلّق · ${loc.pendingLatitude}, ${loc.pendingLongitude}`}/>
     <Space wrap>
      <Button type="primary" loading={busy} onClick={()=>void review(true)}>اعتماد الموقع الجديد</Button>
      <Button danger disabled={busy} onClick={()=>void review(false)}>رفض التعديل</Button>
     </Space>
    </>:null}
   </>}
  <Button disabled={busy} onClick={()=>{setNotice('');setAttempt(n=>n+1)}}>تحديث الموقع المنشور</Button>
 </Space></Card>;
}
