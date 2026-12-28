import {useEffect,useRef,useState} from 'react';
import {AppState} from 'react-native';
import {router} from 'expo-router';
import {Body,Button,SectionTitle,Stack} from '@bthwani/ui/components';
import type {FollowedOfferStore,ProductClient,Session,StoreOfferInboxPage,StoreOfferMessage} from '@bthwani/api-client';

function FollowedStores({client,session}:{client:ProductClient;session:Session}){
 const [open,setOpen]=useState(false);
 const [stores,setStores]=useState<FollowedOfferStore[]|null>(null);
 const [attempt,setAttempt]=useState(0);
 const [failed,setFailed]=useState(false);
 const [pending,setPending]=useState<number|null>(null);
 const writing=useRef(false),mounted=useRef(true);
 useEffect(()=>{mounted.current=true;return ()=>{mounted.current=false}},[]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: Retry reloads the saved consent list.
 useEffect(()=>{
  let live=true;setStores(null);setFailed(false);
  if(open)void client.followedOfferStores(session).then(v=>{if(live)setStores(v)},()=>{if(live)setFailed(true)});
  return ()=>{live=false};
 },[client,session,open,attempt]);
 async function stop(id:number){
  if(writing.current)return;
  writing.current=true;setPending(id);setFailed(false);
  try{
   await client.setStoreOfferFollow(session,id,false);
   if(mounted.current)setStores(v=>v?.filter(s=>s.storeId!==id)??null);
  }catch{
   if(mounted.current){setStores(null);setFailed(true)}
  }finally{writing.current=false;if(mounted.current)setPending(null)}
 }
 return <Stack gap="xs">
  <Button variant="secondary" expanded={open} onPress={()=>setOpen(v=>!v)}>إدارة المتاجر المتابَعة</Button>
  {open?<>
   {failed?<><Body role="alert" color="warning">تعذر تأكيد الحالة. حدّث قائمة المتابعة للتحقق.</Body>
    <Button variant="secondary" onPress={()=>setAttempt(v=>v+1)}>تحديث المتابعة</Button></>:null}
   {!stores&&!failed?<Body role="status">جارٍ تحميل المتاجر…</Body>:null}
   {stores?.length===0?<Body color="muted">لا تتابع عروض أي متجر حاليًا.</Body>:null}
   {stores?.map(store=><Stack key={store.storeId} gap="xs">
    <Body emphasis="strong">{store.name}</Body>
    {!store.published?<Body color="muted">المتجر غير منشور حاليًا.</Body>:null}
    <Button variant="ghost" disabled={pending!==null} onPress={()=>void stop(store.storeId)}>
     {pending===store.storeId?'جارٍ الإيقاف…':`إيقاف متابعة ${store.name}`}
    </Button>
   </Stack>)}
  </>:null}
 </Stack>;
}

export function CustomerStoreOfferNotifications({client,session}:{client:ProductClient;session:Session}){
 const [page,setPage]=useState<StoreOfferInboxPage|null>(null);
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [attempt,setAttempt]=useState(0);
 const [failed,setFailed]=useState(false);
 const [pending,setPending]=useState<number|null>(null);
 const [notice,setNotice]=useState('');
 const writing=useRef(false),mounted=useRef(true);
 useEffect(()=>{mounted.current=true;return ()=>{mounted.current=false}},[]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: Page changes and retries request fresh data.
 useEffect(()=>{
  let live=true,active=AppState.currentState!=='background'&&AppState.currentState!=='inactive',generation=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  setPage(null);setFailed(false);
  async function refresh(){
   const current=++generation;
   try{
    const result=await client.storeOfferInbox(session,before);
    if(live&&active&&current===generation){setPage(result);setFailed(false)}
   }catch{
    if(live&&active&&current===generation){setPage(null);setFailed(true)}
   }finally{
    if(live&&active&&current===generation)timer=setTimeout(()=>void refresh(),15000);
   }
  }
  const sub=AppState.addEventListener('change',state=>{
   active=state==='active';generation++;
   if(timer!==undefined)clearTimeout(timer);
   if(active)void refresh();
   else setPage(null);
  });
  if(active)void refresh();
  return ()=>{live=false;generation++;sub.remove();if(timer!==undefined)clearTimeout(timer)};
 },[client,session,before,attempt]);
 async function open(message:StoreOfferMessage){
  if(writing.current)return;
  writing.current=true;setPending(message.itemId);setNotice('');
  try{
   const current=message.read?message:await client.readStoreOfferMessage(session,message.itemId);
   if(!mounted.current)return;
   setPage(p=>p?{...p,unreadCount:Math.max(0,p.unreadCount-Number(!message.read)),
    items:p.items.map(i=>i.itemId===current.itemId?current:i)}:p);
   if(current.withdrawn){
    try{
     await client.publicStore(current.storeId);
     if(mounted.current)router.push({pathname:'/store/[id]',params:{id:String(current.storeId),from:'offer-alerts'}});
    }catch{if(mounted.current)setNotice('انتهى العرض والمتجر غير متاح حاليًا.')}
   }else{
    router.push({pathname:'/store/[id]',params:{id:String(current.storeId),
     ...(current.measured?{measuredItem:String(current.itemId)}:{item:String(current.itemId)}),from:'offer-alerts'}});
   }
  }catch{
   if(mounted.current){setPage(null);setFailed(true);setNotice('تعذر تأكيد القراءة. حدّث الإشعارات للتحقق.');setAttempt(v=>v+1)}
  }finally{writing.current=false;if(mounted.current)setPending(null)}
 }
 const tail=page?.items.at(-1);
 return <Stack gap="sm">
  <SectionTitle>عروض المتاجر الجديدة</SectionTitle>
  <Body color="muted">تنبيهات تسويقية للمتاجر التي اخترت متابعتها.</Body>
  <FollowedStores client={client} session={session}/>
  {notice?<Body role="alert" color="warning">{notice}</Body>:null}
  {failed?<><Body role="alert" color="warning">تعذر تحميل إشعارات المتاجر.</Body>
   <Button variant="secondary" onPress={()=>setAttempt(v=>v+1)}>إعادة تحميل الإشعارات</Button></>:
   !page?<Body role="status">جارٍ تحميل إشعارات المتاجر…</Body>:
   page.items.length===0?<Body color="muted">لا توجد عروض جديدة في هذه الصفحة.</Body>:
   page.items.map(message=><Stack key={message.itemId} background="surface" borderWidth={1} borderColor="border" radius="card" padding="md" gap="xs">
    <Body emphasis="strong">{message.title}</Body>
    <Body color="muted">{message.storeName}{message.read?' · تمت القراءة':' · جديد'}</Body>
    {message.withdrawn?<Body color="muted">انتهى العرض. يمكنك استعراض المتجر الحالي إن كان متاحًا.</Body>:null}
    <Button variant="secondary" disabled={pending!==null} onPress={()=>void open(message)}>
     {pending===message.itemId?'جارٍ الفتح…':message.withdrawn?'فتح المتجر الحالي':'فتح العرض'}
    </Button>
   </Stack>)}
  {back.length?<Button variant="ghost" disabled={pending!==null} onPress={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>السابق</Button>:null}
  {page?.more&&tail?<Button variant="ghost" disabled={pending!==null} onPress={()=>{setBack(v=>[...v,before]);setBefore(tail.itemId)}}>المزيد</Button>:null}
 </Stack>;
}
