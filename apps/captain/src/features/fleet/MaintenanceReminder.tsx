import {useCallback,useEffect,useRef,useState} from 'react';
import {ServiceError,type CaptainVehicle,type CaptainMaintenanceReminder,type Session,type productClient} from '@bthwani/api-client';
import {Banner,Body,Button,Card,Field,Row,Stack} from '@bthwani/ui-expo/components';
import {maintenanceToday,maintenanceAfter,validMaintenanceDate} from './maintenance-date';

type Props={client:ReturnType<typeof productClient>;session:Session;vehicle:CaptainVehicle;initialOpen?:boolean};
export function MaintenanceReminder({client,session,vehicle,initialOpen=false}:Props){
 const [open,setOpen]=useState(initialOpen),[saved,setSaved]=useState<CaptainMaintenanceReminder|null>(null);
 const [date,setDate]=useState(''),[busy,setBusy]=useState(false),[message,setMessage]=useState('');
 const lock=useRef(false);
 const load=useCallback(async()=>{
  const value=await client.captainMaintenanceReminder(session);
  if(value.captainPersonId!==vehicle.captainPersonId)throw new ServiceError(503);
  setSaved(value);setDate(value.nextDue??'');return value;
 },[client,session,vehicle.captainPersonId]);
 useEffect(()=>{
  if(!open)return;
  let live=true;setSaved(null);setBusy(true);setMessage('');
  void client.captainMaintenanceReminder(session).then(value=>{
   if(!live)return;
   if(value.captainPersonId!==vehicle.captainPersonId)throw new ServiceError(503);
   setSaved(value);setDate(value.nextDue??'');
  }).catch(()=>{if(live)setMessage('تعذر تحميل التذكير. أعد المحاولة.')})
   .finally(()=>{if(live)setBusy(false)});
  return ()=>{live=false};
 },[open,client,session,vehicle.captainPersonId]);
 async function save(nextDue:string|null){
  if(!saved||lock.current)return;
  lock.current=true;setBusy(true);setMessage('');
  try{
   const out=await client.updateCaptainMaintenanceReminder(session,{revision:saved.revision,nextDue});
   if(out.captainPersonId!==vehicle.captainPersonId)throw new ServiceError(503);
   setSaved(out);setDate(out.nextDue??'');setMessage(nextDue?'حُفظ تذكير الصيانة.':'مُسح التذكير.');
  }catch(e){
   try{
    const current=await load();
    setMessage(current.nextDue===nextDue?'التذكير محفوظ.':'تغير التذكير. راجع التاريخ الحالي.');
   }catch{setSaved(null);setMessage('تعذر تأكيد النتيجة. حدّث التذكير قبل المحاولة.')}
  }finally{lock.current=false;setBusy(false)}
 }
 async function refresh(){
  if(lock.current)return;
  lock.current=true;setBusy(true);setMessage('');
  try{await load()}catch{setSaved(null);setMessage('تعذر تحميل التذكير. أعد المحاولة.')}
  finally{lock.current=false;setBusy(false)}
 }
 return <Card gap="sm" padding="md">
  <Button variant="secondary" expanded={open} disabled={busy} onPress={()=>setOpen(v=>!v)}>تذكير صيانة شخصي</Button>
  {open?<Stack gap="sm">
   <Body size="caption" color="muted">اختياري، لمساعدتك في تذكر صيانة مركبتك.</Body>
   {message?<Banner tone="info" role="status">{message}</Banner>:null}
   {saved?.nextDue?<Body>{saved.nextDue<=maintenanceToday()?'موعد الصيانة مستحق':'موعد الصيانة'} · {saved.nextDue}</Body>:null}
   {saved?<><Body>تذكيري بعد</Body>
    <Row gap="xs" flexWrap="wrap">
     {[7,30,90].map(days=><Button key={days} compact variant="secondary" disabled={busy} onPress={()=>void save(maintenanceAfter(days))}>{days} يومًا</Button>)}
    </Row>
    <Field label="تاريخ آخر تختاره" placeholder="YYYY-MM-DD" value={date} disabled={busy} onChangeText={setDate} maxLength={10}/>
    <Row gap="sm" flexWrap="wrap">
     <Button variant="primary" disabled={busy||!validMaintenanceDate(date)||date===saved.nextDue} onPress={()=>void save(date)}>حفظ التذكير</Button>
     {saved.nextDue?<Button variant="ghost" disabled={busy} onPress={()=>void save(null)}>تمت الصيانة، مسح التذكير</Button>:null}
    </Row>
   </>:null}
   <Button variant="ghost" disabled={busy} onPress={()=>void refresh()}>تحديث التذكير</Button>
  </Stack>:null}
 </Card>;
}
