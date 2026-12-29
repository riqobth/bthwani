import {useCallback,useEffect,useRef,useState} from 'react';
import {Platform} from 'react-native';
import * as SecureStore from 'expo-secure-store';
import {uuid} from 'expo';
import {formatMoney,isDefiniteWriteRejection,type ProductClient,type Session,type Order} from '@bthwani/api-client';
import {Banner,Body,Button,Stack} from '@bthwani/ui/components';
import {validItemRemovalDecision,type ItemRemovalDecision} from './item-removal-command';
import {ItemRemovalHelp,type ItemRemovalOutcome} from './ItemRemovalNotice';

const keychain={keychainAccessible:SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY};
function slot(scope:string|undefined,id:number){
 if(!scope||!/^[a-f0-9]{64}$/.test(scope))return null;
 const partition=Platform.OS==='web'?globalThis.location.origin:
  JSON.stringify([process.env.EXPO_PUBLIC_API_URL,process.env.EXPO_PUBLIC_IDENTITY_URL]);
 const environment=Array.from(partition,c=>c.charCodeAt(0).toString(16).padStart(4,'0')).join('');
 const key='bthwani.customer.item-removal.v1.'+scope+'.'+environment+'.'+id;
 const readRaw=()=>Platform.OS==='web'?globalThis.sessionStorage.getItem(key):SecureStore.getItem(key,keychain)||null;
 const writeRaw=(raw:string|null)=>{
  if(Platform.OS==='web'){
   if(raw===null)globalThis.sessionStorage.removeItem(key);else globalThis.sessionStorage.setItem(key,raw);
  }else SecureStore.setItem(key,raw??'',keychain);
 };
 return {
  read():ItemRemovalDecision|null{
   const raw=readRaw();if(!raw)return null;
   const value:unknown=JSON.parse(raw);if(!validItemRemovalDecision(value))throw new Error('Invalid checkpoint');
   return value;
  },
  write(value:ItemRemovalDecision){
   if(!validItemRemovalDecision(value)||readRaw())return false;
   const raw=JSON.stringify(value);writeRaw(raw);return readRaw()===raw;
  },
  clear(requestId:string){
   try{
    if(this.read()?.requestId!==requestId)return false;
    writeRaw(null);return !readRaw();
   }catch{return false}
  },
 };
}

type Proposal=NonNullable<Awaited<ReturnType<ProductClient['readOrderItemRemoval']>>>;
export function CustomerItemRemoval({client,session,order,busy,onChanged,onRefresh}:{
 client:ProductClient;session:Session;order:Order;busy:boolean;onChanged?:(outcome:ItemRemovalOutcome)=>void;onRefresh?:()=>void;
}){
 const [opened,setOpened]=useState(false);
 const [proposal,setProposal]=useState<Proposal|null>(null);
 const [pending,setPending]=useState<ItemRemovalDecision|null>(null);
 const [storageFailed,setStorageFailed]=useState(false);
 const [loading,setLoading]=useState(false);
 const [notice,setNotice]=useState('');
 const active=useRef(true);
 const generation=useRef(0);
 const lock=useRef(false);
 const scope=client.context(session);
 const matchesOrder=!!proposal&&proposal.orderId===order.id&&proposal.expectedRevision===order.revision&&
  proposal.quote.currency===order.currency&&proposal.quote.currentTotalMinor===order.totalMinor&&
  proposal.itemIds.every(id=>order.items.some(item=>item.itemId===id));
 const load=useCallback(async()=>{
  const run=++generation.current;
  setLoading(true);setNotice('');
  try{
   const saved=slot(scope,order.id);
   if(!saved)throw new Error('Storage unavailable');
   const command=saved.read();
   const value=await client.readOrderItemRemoval(session,order.id);
   if(!active.current||run!==generation.current)return;
   if(command&&value?.proposalId===command.proposalId&&
      value.state===(command.accept?'accepted':'rejected')){
    if(saved.clear(command.requestId)){
     setPending(null);onChanged?.({state:command.accept?'accepted':'rejected',orderId:order.id,storeId:order.storeId});
    }else{
     setPending(command);setNotice('تأكد القرار، وتعذّر إغلاق سجل المحاولة. أعد التحقق.');
    }
   }else setPending(command);
   setProposal(value);setStorageFailed(false);
  }catch{if(active.current&&run===generation.current){setNotice('تعذّر قراءة اقتراح التعديل أو سجل المحاولة. أعد التحقق قبل المتابعة.');setStorageFailed(true)}}
  finally{if(active.current&&run===generation.current)setLoading(false)}
 },[client,session,scope,order.id,order.storeId,onChanged]);
 useEffect(()=>{
  active.current=true;
  let recover=false;
  try{recover=!!slot(scope,order.id)?.read()}catch{recover=true}
  if(order.itemRemovalPending||recover){setOpened(true);void load()}
  return ()=>{active.current=false;generation.current++};
 },[scope,order.id,order.itemRemovalPending,load]);
 async function decide(accept:boolean){
  if(lock.current||busy||storageFailed||(!pending&&(!proposal||proposal.state!=='pending'||!matchesOrder)))return;
  const saved=slot(scope,order.id);if(!saved)return;
  let command=pending;
  if(!command){
   if(!proposal)return;
   if(Platform.OS==='web'&&typeof globalThis.crypto?.randomUUID!=='function'){
    setNotice('تعذّر إنشاء معرّف آمن للمحاولة.');return;
   }
   command={requestId:uuid.v4(),expectedRevision:proposal.expectedRevision,proposalId:proposal.proposalId,accept};
   try{if(!saved.write(command))throw new Error('Checkpoint unavailable')}
   catch{setNotice('تعذّر حفظ محاولة آمنة. لم يُرسل القرار.');return}
  }
  lock.current=true;setPending(command);setLoading(true);setNotice('');
  try{
   const result=await client.decideOrderItemRemoval(session,order.id,command);
   const cleared=saved.clear(command.requestId);
   if(!active.current)return;
   setProposal(result);
   if(!cleared){
    setNotice('تأكد القرار، وتعذّر إغلاق سجل المحاولة. أعد التحقق.');return;
   }
   setPending(null);setNotice(command.accept?'تم قبول تعديل الطلب.':'تم رفض تعديل الطلب.');
   onChanged?.({state:command.accept?'accepted':'rejected',orderId:order.id,storeId:order.storeId});
  }catch(error){
   if(isDefiniteWriteRejection(error)){
    const cleared=saved.clear(command.requestId);
    if(active.current){
     if(cleared){setPending(null);await load();setNotice('تعذّر تنفيذ القرار أو تغيّر الطلب. راجع الحالة الحالية.')}
     else setNotice('تعذّر إغلاق سجل المحاولة. أعد التحقق من الحالة.');
    }
   }else if(active.current)setNotice('لم تتأكد النتيجة. تحقق من الحالة أو أعد إرسال القرار نفسه.');
  }finally{lock.current=false;if(active.current)setLoading(false)}
 }
 if(!opened)return order.itemRemovalPending?<Button variant="tonal" disabled={busy} onPress={()=>{setOpened(true);void load()}}>مراجعة اقتراح إزالة أصناف</Button>:null;
 return <Stack gap="sm">
  {loading?<Body role="status">جارٍ التحقق من تعديل الطلب…</Body>:null}
  {notice?<Banner tone="info" role="status">{notice}</Banner>:null}
  {proposal?<>
   <Body emphasis="strong">اقتراح إزالة أصناف من المتجر</Body>
   {proposal.itemIds.map(id=>{
    const item=order.items.find(i=>i.itemId===id);
    return <Body key={id}>{item?
     `${item.title} · ${item.measuredQuantity?item.measuredQuantity.requestedBase+' '+item.measuredQuantity.baseUnit:item.quantity+' × '+item.unit} · قيمة السطر \u2066${formatMoney(item.lineTotalMinor,order.currency)}\u2069`:
     'الصنف رقم '+id}</Body>;
   })}
   <Body>السبب · {proposal.reason}</Body>
   <Body>الإجمالي قبل الإزالة · {formatMoney(proposal.quote.currentTotalMinor,proposal.quote.currency)}</Body>
   <Body>الإجمالي بعد الإزالة · {formatMoney(proposal.quote.newTotalMinor,proposal.quote.currency)}</Body>
   {proposal.quote.discountMinor>0?<Body>الخصم بعد الإزالة · {formatMoney(proposal.quote.discountMinor,proposal.quote.currency)}</Body>:null}
   <Body>المحفظة بعد الإزالة · {formatMoney(proposal.quote.newWalletMinor,proposal.quote.currency)}</Body>
   <Body>النقد بعد الإزالة · {formatMoney(proposal.quote.newCashMinor,proposal.quote.currency)}</Body>
   {proposal.quote.walletReleaseMinor>0?<Body>المبلغ الذي يعود للمحفظة · {formatMoney(proposal.quote.walletReleaseMinor,proposal.quote.currency)}</Body>:null}
   {proposal.state==='pending'&&!matchesOrder&&!pending?<Stack gap="xs">
    <Body role="alert" color="warning">تغيّرت بيانات الطلب المعروضة. حدّث الطلب قبل الموافقة.</Body>
    {onRefresh?<Button variant="secondary" disabled={busy||loading} onPress={onRefresh}>تحديث بيانات الطلب</Button>:null}
   </Stack>:null}
   {proposal.state==='pending'&&matchesOrder&&!pending&&!storageFailed?<>
    <Body color="muted">لن تتغير الأصناف أو المبالغ إلا بموافقتك.</Body>
    <Button disabled={busy||loading} onPress={()=>void decide(true)}>الموافقة على إزالة الأصناف</Button>
    <Button variant="secondary" disabled={busy||loading} onPress={()=>void decide(false)}>رفض الإزالة</Button>
   </>:null}
   {proposal.state!=='pending'?<Body role="status">{{accepted:'تم قبول الإزالة.',rejected:'تم رفض الإزالة.',stale:'تغيّر الطلب ولم يعد الاقتراح صالحًا.'}[proposal.state]}</Body>:null}
  </>:!loading&&!storageFailed?<Body role="status">لا يوجد اقتراح إزالة لهذا الطلب.</Body>:null}
  {storageFailed||proposal?.state==='stale'||proposal?.state==='rejected'?<ItemRemovalHelp orderId={order.id} storeId={order.storeId}/>:null}
  {pending?<Button disabled={busy||loading||storageFailed} onPress={()=>void decide(pending.accept)}>{pending.accept?'إعادة إرسال الموافقة نفسها':'إعادة إرسال الرفض نفسه'}</Button>:null}
  <Button variant="secondary" disabled={busy||loading} onPress={()=>void load()}>تحديث حالة الاقتراح</Button>
  {!pending?<Button variant="ghost" disabled={busy||loading} onPress={()=>setOpened(false)}>إغلاق المراجعة</Button>:null}
 </Stack>;
}
