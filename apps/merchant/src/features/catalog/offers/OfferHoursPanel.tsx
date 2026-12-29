import {useCallback,useEffect,useRef,useState} from 'react';
import {isValidWeeklyHours,ServiceError,type OfferHours,type OfferHoursInput,type WeeklyHours} from '@bthwani/api-client';
import {Banner,Body,Button,Stack} from '@bthwani/ui/components';
import {WeeklyScheduleEditor,type EditableWeeklyHours} from '../../stores/schedule/WeeklyScheduleEditor';
import type {GTINAccess} from '../identity/GTINLookup';

const days=['الأحد','الاثنين','الثلاثاء','الأربعاء','الخميس','الجمعة','السبت'];
const empty=():WeeklyHours=>days.map(()=>[]);
const plain=(hours:EditableWeeklyHours):WeeklyHours=>hours.map(day=>day.map(({opensAt,closesAt})=>({opensAt,closesAt})));

export function OfferHoursPanel({access,itemId,blocked=false}:{access:GTINAccess;itemId:number;blocked?:boolean}){
 const {client,session,storeId}=access;
 const [current,setCurrent]=useState<OfferHours>();
 const [enabled,setEnabled]=useState(false);
 const [hours,setHours]=useState<EditableWeeklyHours>(()=>days.map(()=>[]));
 const [attempt,setAttempt]=useState<OfferHoursInput>();
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const running=useRef(false);
 const key=useRef(0);
 const apply=useCallback((value:OfferHours)=>{
  setCurrent(value);setEnabled(value.orderingHours!==null);
  setHours((value.orderingHours??empty()).map(day=>day.map(p=>({...p,key:key.current++}))));
 },[]);
 useEffect(()=>{
  let active=true;
  client.offerHours(session,storeId,itemId).then(value=>{if(active)apply(value);})
   .catch(()=>{if(active)setMessage('تعذر تحميل ساعات العرض. أعد المحاولة.');});
  return ()=>{active=false;};
 },[apply,client,session,storeId,itemId]);
 const configured=plain(hours);
 const valid=!enabled||isValidWeeklyHours(configured);
 const changed=JSON.stringify(enabled?configured:null)!==JSON.stringify(current?.orderingHours??null);
 const locked=blocked||busy||!!attempt;
 function refresh(){
  if(running.current)return;
  running.current=true;setBusy(true);setMessage('');
  void client.offerHours(session,storeId,itemId).then(value=>{apply(value);setAttempt(undefined);})
   .catch(()=>setMessage('تعذر تحميل ساعات العرض. أعد المحاولة.'))
   .finally(()=>{running.current=false;setBusy(false);});
 }
 async function save(){
  if(running.current||blocked||!current||(!attempt&&(!valid||!changed)))return;
  const command=attempt??{revision:current.revision,orderingHours:enabled?configured:null};
  running.current=true;setBusy(true);setAttempt(command);setMessage('');
  try{
   const result=await client.setOfferHours(session,storeId,itemId,command);
   apply(result);setAttempt(undefined);setMessage('تم حفظ ساعات العرض.');
  }catch(error){
   if(error instanceof ServiceError&&[400,404,409].includes(error.status)){
    setAttempt(undefined);setCurrent(undefined);
    void client.offerHours(session,storeId,itemId).then(apply).catch(()=>setCurrent(undefined));
    setMessage('لم يُقبل التعديل. راجع ساعات العرض الحالية.');
   }else setMessage('لم تتأكد نتيجة الحفظ. أعد تأكيد التعديل نفسه أو تحقق من الساعات الحالية.');
  }finally{running.current=false;setBusy(false);}
 }
 function add(day:number){
  const id=key.current++;
  setHours(prev=>prev.map((periods,i)=>i===day?[...periods,{key:id,opensAt:'',closesAt:''}]:periods));
 }
 function update(day:number,index:number,field:'opensAt'|'closesAt',value:string){
  setHours(prev=>prev.map((periods,i)=>i===day?periods.map((p,j)=>j===index?{...p,[field]:value}:p):periods));
 }
 function remove(day:number,index:number){
  setHours(prev=>prev.map((periods,i)=>i===day?periods.filter((_,j)=>j!==index):periods));
 }
 return <Stack gap="xs">
  <Body color="muted">ساعات العرض مستقلة عن ساعات المتجر وتغطية التوصيل. يجب تحقق جميع الشروط عند الطلب.</Body>
  {current?<WeeklyScheduleEditor subject="offer" dayNames={days} weeklyHours={hours} scheduleEnabled={enabled}
   savedScheduleEnabled={false} openNow={false} hoursValid={valid} hoursChanged={changed} busy={locked}
   onSetScheduleEnabled={setEnabled} onAddPeriod={add} onUpdatePeriod={update} onRemovePeriod={remove}
   onSave={()=>void save()}/>:null}
  {attempt?<Button disabled={blocked||busy} onPress={()=>void save()}>إعادة تأكيد حفظ الساعات</Button>:null}
  {message?<Banner role="status" tone={attempt?'warning':'info'}>{message}</Banner>:null}
  {(!current||attempt)?<Button variant="secondary" disabled={blocked||busy} onPress={refresh}>التحقق من ساعات العرض الحالية</Button>:null}
 </Stack>;
}
