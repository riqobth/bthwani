import {parseIntegerInput,ServiceError,type LotExpiryAlert,type LotExpiryPreference,type ProductClient,type Session} from '@bthwani/api-client';
import {Badge,Banner,Body,Button,Card,Field,Row,Stack} from '@bthwani/ui/components';
import {useNotificationRead} from '@bthwani/ui/notification-read';
import {useCallback,useEffect,useRef,useState} from 'react';

export function LotExpiryNotifications({client,session,storeId,busy,onOpen}:{
 client:ProductClient;session:Session;storeId:number;busy:boolean;onOpen:(alert:LotExpiryAlert)=>void;
}){
 const [pref,setPref]=useState<LotExpiryPreference>();
 const [expanded,setExpanded]=useState(false);
 const [draft,setDraft]=useState('7');
 const [pending,setPending]=useState(false);
 const [message,setMessage]=useState('');
 const [failed,setFailed]=useState(false);
 const [version,setVersion]=useState(0);
 const [alertVersion,setAlertVersion]=useState(0);
 const [after,setAfter]=useState<string>();
 const [back,setBack]=useState<(string|undefined)[]>([]);
 const generation=useRef(0),writing=useRef(false);
 // biome-ignore lint/correctness/useExhaustiveDependencies: Version explicitly retries the preference read.
 useEffect(()=>{
  const current=++generation.current;
  setPref(undefined);setExpanded(false);setDraft('7');setPending(false);setMessage('');setFailed(false);
  setAfter(undefined);setBack([]);writing.current=false;
  void client.lotExpiryPreference(session,storeId).then(p=>{
   if(current===generation.current){setPref(p);setDraft(String(p.days??7))}
  },()=>{if(current===generation.current)setFailed(true)});
  return ()=>{generation.current++};
 },[client,session,storeId,version]);
 const read=useCallback(()=>client.lotExpiryAlerts(session,storeId,after),[client,session,storeId,after]);
 const result=useNotificationRead(read,alertVersion,!!pref?.days);
 const page=result?.kind==='ready'?result.value:undefined;
 async function save(days:number|null){
  if(!pref||writing.current||busy)return;
  const current=generation.current;writing.current=true;setPending(true);setMessage('');
  try{
   const value=await client.setLotExpiryPreference(session,storeId,{days,revision:pref.revision});
   if(current!==generation.current)return;
   setPref(value);setDraft(String(value.days??7));setAfter(undefined);setBack([]);setAlertVersion(v=>v+1);
   setMessage(value.days===null?'أُوقفت تنبيهات انتهاء الدفعات.':'حُفظت مدة تنبيه انتهاء الدفعات.');
  }catch(error){
   if(current!==generation.current)return;
   try{
    const value=await client.lotExpiryPreference(session,storeId);
    if(current!==generation.current)return;
    setPref(value);setDraft(String(value.days??7));
    setMessage(value.days===days?'الإعداد الحالي يطابق القيمة المطلوبة.':
     error instanceof ServiceError&&error.status===409?'تغيّر الإعداد. راجع القيمة الحالية.':'لم تتأكد نتيجة الحفظ. عُرض الإعداد الحالي.');
   }catch{if(current===generation.current){setPref(undefined);setFailed(true);setMessage('لم تتأكد نتيجة الحفظ. أعد قراءة الإعداد.')}}
  }finally{if(current===generation.current){writing.current=false;setPending(false)}}
 }
 async function open(item:LotExpiryAlert){
  if(writing.current||busy)return;
  const current=generation.current;writing.current=true;setPending(true);setMessage('');
  try{
   const value=await client.readLotExpiryAlert(session,storeId,item.balanceId,item.expiresOn);
   if(current===generation.current)onOpen(value);
  }catch{if(current===generation.current){setMessage('تعذّر فتح التنبيه أو تغيّر الرصيد. أعد قراءة التنبيهات.');setAfter(undefined);setBack([]);setAlertVersion(v=>v+1)}}
  finally{if(current===generation.current){writing.current=false;setPending(false)}}
 }
 const days=parseIntegerInput(draft,1,90);
 return <Card padding="md" gap="sm" testID="lot-expiry-notifications">
  <Body emphasis="strong">تنبيهات انتهاء الدفعات</Body>
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  {failed?<><Body>تعذّر قراءة إعداد التنبيه.</Body><Button compact variant="secondary" onPress={()=>setVersion(v=>v+1)}>إعادة قراءة الإعداد</Button></>:
   !pref?<Body role="status">جارٍ قراءة إعداد التنبيه.</Body>:<>
    <Button variant="secondary" expanded={expanded} disabled={busy||pending} onPress={()=>setExpanded(v=>!v)}>
     {pref.days===null?'إعداد تنبيه انتهاء الدفعات':`التنبيه مفعّل قبل ${pref.days} يوم`}
    </Button>
    {expanded?<Stack gap="sm">
     <Body>اختر المدة لعرض الدفعات ذات الرصيد المتبقي، بما فيها الدفعات المنتهية. لا ينشئ التنبيه أمر شراء.</Body>
     <Field label="عدد الأيام قبل الانتهاء" value={draft} onChangeText={setDraft} keyboardType="numeric" disabled={busy||pending}/>
     <Row gap="sm" flexWrap="wrap">
      <Button disabled={busy||pending||days===null||days===pref.days} onPress={()=>{if(days!==null)void save(days)}}>حفظ تنبيه الدفعات</Button>
      {pref.days!==null?<Button compact variant="secondary" disabled={busy||pending} onPress={()=>void save(null)}>إيقاف التنبيه</Button>:null}
     </Row>
    </Stack>:null}
    {pref.days!==null?result?.kind==='unavailable'?<Button compact variant="secondary" onPress={()=>setAlertVersion(v=>v+1)}>إعادة قراءة التنبيهات</Button>:
     !page?<Body role="status">جارٍ قراءة الدفعات.</Body>:!page.items.length?<Body>لا توجد دفعات ضمن المدة المحددة.</Body>:
     page.items.map(item=><Stack key={item.balanceId} gap="xs">
      <Row gap="xs" alignItems="center" flexWrap="wrap"><Body emphasis="strong">{item.title} · {item.locationName}</Body>
       <Badge tone={item.read?'neutral':'warning'}>{item.read?'مقروء':'جديد'}</Badge></Row>
      <Body>الدفعة {item.code} · الانتهاء {item.expiresOn} · الرصيد {item.quantity} {item.unit}</Body>
      <Button variant="secondary" disabled={busy||pending} onPress={()=>void open(item)}>فتح مخزون الدفعة {item.code}</Button>
     </Stack>):null}
    {pref.days!==null?<Row gap="sm">
     {back.length?<Button compact variant="secondary" onPress={()=>{setAfter(back.at(-1));setBack(v=>v.slice(0,-1))}}>السابق</Button>:null}
     {page?.next?<Button variant="secondary" onPress={()=>{setBack(v=>[...v,after]);setAfter(page.next??undefined)}}>المزيد</Button>:null}
    </Row>:null}
   </>}
 </Card>;
}
