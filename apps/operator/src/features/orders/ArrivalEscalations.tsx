import {useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Input,Space,Typography} from 'antd';
import {ServiceError,type DeliveryArrival,type productClient,type Session} from '@bthwani/api-client';

type Client=ReturnType<typeof productClient>;
export function ArrivalEscalations({client,session,active,onNavigate,onUnauthorized}:{
 client:Client;session:Session;active:boolean;onNavigate:(key:string,id?:number)=>void;onUnauthorized:()=>void
}){
 const [rows,setRows]=useState<DeliveryArrival[]>();
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [more,setMore]=useState(false);
 const [error,setError]=useState('');
 const [version,setVersion]=useState(0);
 const [selected,setSelected]=useState<number>();
 const [text,setText]=useState('');
 const [busy,setBusy]=useState(false);
 const pending=useRef<{id:number;key:string;message:string}>(undefined);
 const running=useRef(false);
 useEffect(()=>{
  void version;
  if(!active){setRows(undefined);return}
  let live=true;let timer:ReturnType<typeof setTimeout>|undefined;
  async function load(){
   try{
    const page=await client.deliveryArrivalEscalations(session,before);
    if(live){setRows(page.items);setMore(page.more);setError('')}
   }catch(e){if(live){setRows(undefined);setError('تعذّر تحميل تصعيدات الوصول.');
    if(e instanceof ServiceError&&e.status===401)onUnauthorized()}}
   finally{if(live)timer=setTimeout(()=>void load(),15000)}
  }
  setRows(undefined);void load();
  return ()=>{live=false;if(timer!==undefined)clearTimeout(timer)};
 },[client,session,active,before,version,onUnauthorized]);
 const refresh=()=>setVersion(v=>v+1);
 const current=rows?.find(r=>r.orderId===selected);
 async function submit(){
  if(!current||running.current)return;
  const message=text.trim();
  if(!message){setError('أدخل نص المتابعة أولًا.');return}
  running.current=true;setBusy(true);setError('');
  try{
   let result:DeliveryArrival;
   if(current.contactCaseId){
    result=await client.resolveDeliveryArrival(session,current.orderId,message);
   }else{
    const intent=pending.current?.id===current.orderId?pending.current:{id:current.orderId,key:crypto.randomUUID(),message};
    pending.current=intent;
    result=await client.contactDeliveryArrival(session,intent.id,intent.key,intent.message);
   }
   pending.current=undefined;setText('');
   if(result.resolvedAt)setSelected(undefined);
   else setRows(old=>old?.map(row=>row.orderId===result.orderId?result:row));
   refresh();
  }catch(e){
   setError(e instanceof ServiceError&&e.status===409?'تغيرت الحالة. حدّث القائمة قبل المتابعة.':'لم يتأكد الإجراء. أعد المحاولة بالنص نفسه أو حدّث القائمة.');
   refresh();
  }finally{running.current=false;setBusy(false)}
 }
 if(!active)return null;
 return <Card title="تصعيدات وصول الكابتن" extra={<Button onClick={refresh}>تحديث تصعيدات الوصول</Button>}>
  <Space orientation="vertical" style={{width:'100%'}}>
   <Typography.Text type="secondary">طلبات تجاوزت مهلة الانتظار دون رد العميل.</Typography.Text>
   {error?<Alert type="warning" title={error}/>:null}
   {rows===undefined?<Typography.Text role="status">جارٍ تحميل التصعيدات…</Typography.Text>:
    !rows.length?<Typography.Text>لا توجد تصعيدات مستحقة.</Typography.Text>:
    rows.map(row=><Space key={row.orderId} orientation="vertical" style={{width:'100%'}}>
     <Button onClick={()=>{setSelected(row.orderId);setText('');pending.current=undefined;setError('')}}>متابعة الطلب #{row.orderId}</Button>
     {current?.orderId===row.orderId?<>
      {row.contactCaseId?<Button onClick={()=>onNavigate('support',row.contactCaseId??undefined)}>فتح محادثة الدعم</Button>:null}
      <Input.TextArea value={text} maxLength={1000} disabled={busy||!!pending.current}
       onChange={e=>setText(e.target.value)} placeholder={row.contactCaseId?'سجل نتيجة المتابعة':'رسالة للعميل عبر الدعم'}/>
      <Button loading={busy} disabled={!text.trim()} onClick={()=>void submit()}>
       {row.contactCaseId?'تسجيل نتيجة المتابعة':pending.current?'إعادة إرسال الرسالة نفسها':'إرسال رسالة عبر الدعم'}
      </Button>
     </>:null}
    </Space>)}
   <Space>
    <Button disabled={!back.length} onClick={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1));setSelected(undefined)}}>السابق</Button>
    <Button disabled={!more} onClick={()=>{const last=rows?.at(-1);if(last){setBack(v=>[...v,before]);setBefore(last.orderId);setSelected(undefined)}}}>التالي</Button>
   </Space>
  </Space>
 </Card>;
}
