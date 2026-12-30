import {useCallback,useEffect,useRef,useState} from 'react';
import {Platform} from 'react-native';
import * as SecureStore from 'expo-secure-store';
import {uuid} from 'expo';
import {formatMoney,isDefiniteWriteRejection,type ProductClient,type Session,type CoordinateOrderDeliveryRescheduleInput,type OrderDeliveryReschedule} from '@bthwani/api-client';
import {Banner,Body,Button,Row,Stack} from '@bthwani/ui/components';

type Command=CoordinateOrderDeliveryRescheduleInput;
const options={keychainAccessible:SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY};
function storageKey(scope:string|undefined,order:number){
 if(!scope||!/^[a-f0-9]{64}$/.test(scope))return null;
 try{
  const origin=Platform.OS==='web'?globalThis.location.origin:JSON.stringify([
   new URL(process.env.EXPO_PUBLIC_API_URL??'').origin,new URL(process.env.EXPO_PUBLIC_IDENTITY_URL??'').origin]);
  const environment=Array.from(origin,c=>c.charCodeAt(0).toString(16).padStart(4,'0')).join('');
  return `bthwani.captain.reschedule.v1.${environment}.${scope}.${order}`;
 }catch{return null}
}
function valid(value:unknown):value is Command{
 if(!value||typeof value!=='object'||Array.isArray(value))return false;
 const v=value as Command;
 const uuidPattern=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
 return Object.keys(v).length===4&&typeof v.requestId==='string'&&uuidPattern.test(v.requestId)&&
  typeof v.proposalId==='string'&&uuidPattern.test(v.proposalId)&&typeof v.expectedRevision==='string'&&
  /^[1-9][0-9]*$/.test(v.expectedRevision)&&typeof v.confirmed==='boolean';
}
async function read(key:string):Promise<Command|null>{
 const raw=Platform.OS==='web'?localStorage.getItem(key):await SecureStore.getItemAsync(key,options);
 if(raw===null)return null;
 const value:unknown=JSON.parse(raw);
 if(!valid(value))throw new Error('Invalid checkpoint');
 return value;
}
async function save(key:string,command:Command){
 if(await read(key))throw new Error('Pending command');
 const raw=JSON.stringify(command);
 if(Platform.OS==='web')localStorage.setItem(key,raw);else await SecureStore.setItemAsync(key,raw,options);
 if((await read(key))?.requestId!==command.requestId)throw new Error('Checkpoint unavailable');
}
async function clear(key:string,id:string){
 if((await read(key))?.requestId!==id)return;
 if(Platform.OS==='web')localStorage.removeItem(key);else await SecureStore.deleteItemAsync(key,options);
}

export function CaptainDeliveryReschedule({client,session,storeId,orderId,busy}:{client:ProductClient;session:Session;storeId:number;orderId:number;busy:boolean}){
 const key=storageKey(client.context(session),orderId);
 const [opened,setOpened]=useState(false),[loading,setLoading]=useState(false);
 const [proposal,setProposal]=useState<OrderDeliveryReschedule|null>(null);
 const [pending,setPending]=useState<Command|null>(null),[message,setMessage]=useState('');
 const writing=useRef(false),generation=useRef(0);
 const load=useCallback(async()=>{
  if(!key)return;
  const run=++generation.current;
  setLoading(true);setMessage('');
  try{
   const [saved,value]=await Promise.all([read(key),client.readStoreOrderDeliveryReschedule(session,storeId,orderId)]);
   if(run!==generation.current)return;
   setPending(saved);setProposal(value);
  }catch{if(run===generation.current)setMessage('تعذّر التحقق من الاقتراح أو سجل المحاولة. أعد التحقق.')}
  finally{if(run===generation.current)setLoading(false)}
 },[key,client,session,storeId,orderId]);
 useEffect(()=>{
  let active=true;
  if(key)void read(key).then(saved=>{if(active&&saved){setOpened(true);void load()}},()=>{if(active){setOpened(true);setMessage('تعذّر قراءة سجل المحاولة. تواصل مع الدعم.')}});
  return ()=>{active=false;generation.current++};
 },[key,load]);
 async function coordinate(confirmed:boolean){
  if(writing.current||busy||!key)return;
  let command=pending;
  if(!command){
   if(proposal?.state!=='pending'||proposal.deliveryCoordinated)return;
   command={requestId:uuid.v4(),expectedRevision:proposal.expectedRevision,proposalId:proposal.proposalId,confirmed};
  }
  writing.current=true;setLoading(true);setMessage('');
  try{
   if(!pending)await save(key,command);
   setPending(command);
   const value=await client.coordinateOrderDeliveryReschedule(session,storeId,orderId,command);
   await clear(key,command.requestId);
   setPending(await read(key));setProposal(value);
   if(!command.confirmed)setMessage('تعذّر تنسيق الموعد وأُلغي الاقتراح.');
   else if(value.state!=='stale')setMessage('تم تأكيد تنسيق الموعد.');
  }catch(error){
   if(isDefiniteWriteRejection(error)&&[400,409].includes(error.status)){
    try{await clear(key,command.requestId);setPending(await read(key))}catch{}
    setMessage('لم يُقبل التنسيق. حدّث الحالة قبل المتابعة.');
   }else setMessage('لم تتأكد النتيجة. تحقّق من المحاولة المحفوظة قبل المتابعة.');
  }finally{writing.current=false;setLoading(false)}
 }
 if(!opened)return <Button variant="ghost" disabled={busy||!key} onPress={()=>{setOpened(true);void load()}}>مراجعة تنسيق الموعد</Button>;
 return <Stack gap="sm">
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  {loading?<Body role="status">جارٍ التحقق من التنسيق…</Body>:null}
  {proposal?<Stack gap="xs">
   <Body emphasis="strong">اقتراح موعد بديل</Body>
   <Body>{new Date(proposal.proposedWindowStart).toLocaleString('ar-SA')} – {new Date(proposal.proposedWindowEnd).toLocaleString('ar-SA')}</Body>
   <Body>{proposal.reason}</Body>
   {proposal.feeDeltaMinor!==0?<Body>فرق الرسوم · {formatMoney(proposal.feeDeltaMinor,proposal.currency)}</Body>:null}
   {proposal.state==='pending'&&proposal.requiresDeliveryCoordination&&!proposal.deliveryCoordinated&&!pending?
    <Row gap="sm" flexWrap="wrap">
     <Button disabled={busy||loading} onPress={()=>void coordinate(true)}>تأكيد تنسيق الموعد</Button>
     <Button variant="ghost" disabled={busy||loading} onPress={()=>void coordinate(false)}>تعذّر التنسيق</Button>
    </Row>:<Body role="status">{proposal.state==='stale'?'لم يعد هذا الموعد متاحًا للتنسيق.':proposal.deliveryCoordinated?'تم تأكيد التنسيق.':'لا يوجد تنسيق مطلوب حاليًا.'}</Body>}
  </Stack>:!loading?<Body>لا يوجد اقتراح موعد بديل.</Body>:null}
  {pending?<Button disabled={busy||loading} onPress={()=>void coordinate(pending.confirmed)}>إعادة إرسال المحاولة نفسها</Button>:null}
  <Button variant="secondary" disabled={busy||loading} onPress={()=>void load()}>تحديث حالة التنسيق</Button>
 </Stack>;
}
