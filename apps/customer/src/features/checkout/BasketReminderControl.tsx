import {useCallback,useEffect,useLayoutEffect,useRef,useState} from 'react';
import {AppState} from 'react-native';
import {uuid} from 'expo';
import {isDefiniteWriteRejection,ServiceError,type BasketReminder,type BasketReminderItem,type ProductClient,type Session} from '@bthwani/api-client';
import {Body,Button,Card,Row} from '@bthwani/ui/components';
import {useProductDateTime} from '@bthwani/ui/date-time';
import {useNotificationRead} from '@bthwani/ui/notification-read';

type Command={kind:'set';requestId:string;items:BasketReminderItem[]}|{kind:'cancel';id:number};
// A lost response can outlive the checkout screen. Keep the original request
// in memory until a read or a definite response resolves its outcome.
const commands=new Map<string,Command>();
export function clearBasketReminderCommands(){commands.clear()}

function notifyReminderOwner(action:()=>void){
 try{void Promise.resolve(action()).catch(()=>{})}catch{}
}
function basketKey(items:BasketReminderItem[]){
 return JSON.stringify([...items].sort((a,b)=>a.storeId-b.storeId||a.itemId-b.itemId)
  .map(({storeId,itemId,quantity})=>({storeId,itemId,quantity})));
}

type Props={
 client:ProductClient;session:Session;items:BasketReminderItem[];reviewed:boolean;busy?:boolean;
 initialIntent?:{requestId:string;items:BasketReminderItem[];cancelId?:number};
 onIntent:(requestId:string,items:BasketReminderItem[])=>boolean|Promise<boolean>;
 onCancelIntent:(reminder:BasketReminder)=>boolean;
 onPending:(reminder:BasketReminder)=>void;
 onCancelled:(id:number)=>void;
 onRejected:(requestId:string)=>void;
};
export function BasketReminderControl(props:Props){
 const identity=props.client.context(props.session);
 return identity?<ScopedControl key={identity} {...props} identity={identity}/>:null;
}
function ScopedControl({client,session,items,reviewed,busy=false,identity,initialIntent,onIntent,onCancelIntent,onPending,onCancelled,onRejected}:Props&{identity:string}){
 const date=useProductDateTime();
 const [revision,setRevision]=useState(0);
 const [command,setCommand]=useState<Command|undefined>(()=>commands.get(identity)??(
  initialIntent?.cancelId!==undefined?{kind:'cancel',id:initialIntent.cancelId}:
   initialIntent?{kind:'set',requestId:initialIntent.requestId,items:initialIntent.items.map(item=>({...item}))}:undefined
 ));
 const initialCommand=useRef(command);
 const [receipt,setReceipt]=useState<BasketReminder>();
 const [notice,setNotice]=useState('');
 const [writing,setWriting]=useState(false);
 const epoch=useRef(0),active=useRef(true),write=useRef<symbol|null>(null);
 useLayoutEffect(()=>{
  // Restore only on mount. Later parent updates describe the same durable
  // lifecycle and must not recreate a command that has already resolved.
  if(initialCommand.current&&!commands.has(identity))commands.set(identity,initialCommand.current);
 },[identity]);
 const read=useCallback(()=>client.basketReminder(session),[client,session]);
 const result=useNotificationRead(read,revision);
 const pending=result?.kind==='ready'?result.value:undefined;
 const denied=result?.kind==='unavailable'&&result.denied;
 const same=command?.kind==='set'&&basketKey(command.items)===basketKey(items);
 const canReview=reviewed&&items.length>0;
 function remember(value:Command|undefined){
  if(value)commands.set(identity,value);else commands.delete(identity);
  setCommand(value);
 }
 function persistCancel(reminder:BasketReminder){
  let saved=false;
  try{saved=onCancelIntent(reminder)}catch{}
  if(!saved)setNotice('تعذّر حفظ نية الإلغاء محليًا. لم يُرسل طلب الإلغاء.');
  return saved;
 }
 useLayoutEffect(()=>{
  active.current=AppState.currentState!=='background'&&AppState.currentState!=='inactive';
  const sub=AppState.addEventListener('change',state=>{
   active.current=state==='active';epoch.current++;write.current=null;
   setWriting(false);setReceipt(undefined);setNotice('');setRevision(n=>n+1);
  });
  return ()=>{active.current=false;epoch.current++;write.current=null;sub.remove()};
 },[]);
 useEffect(()=>{
  if(result?.kind==='unavailable'&&result.denied){
   commands.delete(identity);setCommand(undefined);setReceipt(undefined);return;
  }
  if(!write.current&&result?.kind==='ready'&&result.value&&command?.kind==='set'&&result.value.requestId===command.requestId&&
   commands.get(identity)?.kind==='set'){
   commands.delete(identity);setCommand(undefined);setReceipt(result.value);
   if(result.value.state==='pending')notifyReminderOwner(()=>onPending(result.value as BasketReminder));
  }
 },[result,command,identity,onPending]);
 async function submit(next:Command,retry=false,cancelAfterSet=false){
  if(write.current||busy||!active.current)return;
  const operation=Symbol(),current=epoch.current;
  let executing=next;
  write.current=operation;remember(next);setWriting(true);setNotice('');
  const valid=()=>active.current&&current===epoch.current&&write.current===operation;
  try{
   if(next.kind==='set'){
    // Persist the intent before the first network write so recovery can use
    // the same request identity even after a process restart.
    let saved=false;
    try{saved=await onIntent(next.requestId,next.items)}catch{}
    if(!valid())return;
    if(!saved){
     if(!retry)remember(undefined);
     setNotice(retry?'تعذّر حفظ طلب التذكير محليًا. تحقّق من الحالة قبل إعادة المحاولة.':'تعذّر حفظ طلب التذكير محليًا. لم يُرسل الطلب.');return;
    }
   }
   let value=next.kind==='set'
    ?await client.setBasketReminder(session,next.requestId,next.items)
    :await client.cancelBasketReminder(session,next.id);
   if(!valid())return;
   if(cancelAfterSet&&next.kind==='set'&&value.state==='pending'){
    // Resolve the original consent first. If cancellation loses its response,
    // retain the server ID so the next attempt only retries cancellation.
    const id=value.id;
    notifyReminderOwner(()=>onPending(value));
    if(!persistCancel(value)){
     remember(undefined);setReceipt(value);setRevision(n=>n+1);return;
    }
    executing={kind:'cancel',id};remember(executing);
    value=await client.cancelBasketReminder(session,id);
    if(!valid())return;
   }
   remember(undefined);setReceipt(value);
   if(value.state==='pending')notifyReminderOwner(()=>onPending(value));
   else if(executing.kind==='cancel'){
    const id=executing.id;notifyReminderOwner(()=>onCancelled(id));
   }else{
    const requestId=executing.requestId;notifyReminderOwner(()=>onRejected(requestId));
   }
   setNotice(value.state==='pending'?'فُعّل تذكير السلة داخل التطبيق.':
    value.state==='cancelled'?'أُلغي التذكير.':'تغيّرت حالة التذكير.');
   setRevision(n=>n+1);
  }catch(error){
   if(!valid())return;
   if(isDefiniteWriteRejection(error)){
    // A conflict may mean another device already created a reminder.
    // Read the owner record before offering another action.
    remember(undefined);setReceipt(undefined);
    if(executing.kind==='set'&&![401,403,404].includes(error.status)){
     const requestId=executing.requestId;notifyReminderOwner(()=>onRejected(requestId));
    }
    if(error instanceof ServiceError&&[401,403,404].includes(error.status))setNotice('تعذّر الوصول إلى التذكير. سجّل الدخول مجددًا.');
    else setNotice('تعذّر تنفيذ الإجراء. راجع السلة وحالة التذكير المحدّثة.');
   }else setNotice('لم تتأكد نتيجة الإجراء. أعد المحاولة للتحقق من الطلب نفسه.');
   setRevision(n=>n+1);
  }finally{
   if(write.current===operation){write.current=null;setWriting(false)}
  }
 }
 function enable(){
  if(!canReview||busy||writing||pending||command)return;
  void submit({kind:'set',requestId:uuid.v4(),items:items.map(item=>({...item}))});
 }
 function cancel(reminder:BasketReminder){
  if(write.current||busy||!active.current)return;
  setNotice('');
  if(persistCancel(reminder))void submit({kind:'cancel',id:reminder.id});
 }
 // The receipt is only a temporary confirmation while a fresh read is pending.
 const current=pending??(result===undefined&&receipt?.state==='pending'?receipt:undefined);
 return <Card padding="md" gap="sm" testID="basket-reminder-control">
  <Body emphasis="strong">تذكير السلة داخل التطبيق</Body>
  <Body color="muted">تذكير واحد بعد 24 ساعة إذا بقيت السلة متاحة. لا يحجز الأصناف ولا يرسل رسائل خارج التطبيق.</Body>
  {notice?<Body role="status">{notice}</Body>:null}
  {denied?<Body role="alert">لم يعد التذكير متاحًا لهذا الحساب.</Body>:
   result?.kind==='unavailable'?<Row gap="sm" flexWrap="wrap">
    <Body role="alert">تعذّر التحقق من حالة التذكير.</Body>
    <Button variant="ghost" disabled={writing||busy} onPress={()=>setRevision(n=>n+1)}>إعادة التحقق</Button>
   </Row>:result===undefined&&!current?<Body role="status">جارٍ التحقق من التذكير…</Body>:null}
  {current?<>
   <Body>التذكير مفعّل · {date(current.dueAt)}</Body>
   <Button variant="secondary" disabled={busy||writing||!!command} onPress={()=>cancel(current)}>إلغاء التذكير</Button>
  </>:null}
  {command?<>
   <Body role="status">{command.kind==='set'&&!same?'الطلب السابق يخص سلة مختلفة. يمكنك التحقق منه وإلغاء تذكيره إن كان مفعّلًا.':'نتيجة الإجراء السابق غير مؤكدة.'}</Body>
   {command.kind==='set'&&(!same||!canReview)?
    <Button variant="secondary" disabled={busy||writing}
     onPress={()=>void submit(command,true,true)}>التحقق من الطلب السابق وإلغاء تذكيره</Button>:
    <Button variant="secondary" disabled={busy||writing}
     onPress={()=>void submit(command,true)}>إعادة محاولة الإجراء نفسه</Button>}
   <Button variant="ghost" disabled={busy||writing} onPress={()=>setRevision(n=>n+1)}>التحقق من الحالة</Button>
  </>:null}
  {!current&&!command&&result?.kind==='ready'?
   <Button variant="secondary" disabled={busy||writing||!canReview} onPress={enable}>تفعيل تذكير السلة مرة واحدة</Button>:null}
  {!canReview&&!current?<Body color="muted">راجع أسعار السلة وتوفر الأصناف أولًا لتفعيل التذكير.</Body>:null}
 </Card>;
}
