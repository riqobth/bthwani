import {useEffect,useState} from 'react';
import {AppState} from 'react-native';
import {ServiceError,type StoreConversations,type ProductClient,type Session} from '@bthwani/api-client';
import {Body,Button,Card,Row,Stack,SectionTitle} from '@bthwani/ui/components';
import {StoreInquiry,InquiryNotifications} from '@bthwani/ui/store-inquiry';
import {useProductDateTime} from '@bthwani/ui/date-time';

export function StoreInquiryInbox({client,session,storeId,onOrder,busy,initialThread}:{client:ProductClient;session:Session;storeId:number;onOrder:(id:number)=>void;busy:boolean;initialThread?:number}){
 const scope=client.context(session);
 if(!scope)return null;
 return <Inbox key={[scope,storeId,initialThread??'none'].join(':')} client={client} session={session} storeId={storeId} onOrder={onOrder} busy={busy} initialThread={initialThread}/>;
}

function Inbox({client,session,storeId,onOrder,busy,initialThread}:{client:ProductClient;session:Session;storeId:number;onOrder:(id:number)=>void;busy:boolean;initialThread?:number}){
 const date=useProductDateTime();
 const [thread,setThread]=useState<number|undefined>(initialThread);
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [page,setPage]=useState<StoreConversations>();
 const [failed,setFailed]=useState(false);
 const [revision,setRevision]=useState(0);
 // biome-ignore lint/correctness/useExhaustiveDependencies: revision requests a fresh read.
 useEffect(()=>{
  let live=true,active=AppState.currentState!=='background'&&AppState.currentState!=='inactive',generation=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  async function load(){
   const n=++generation;
   try{
    const result=await client.storeConversations(session,storeId,before);
    if(!live||!active||n!==generation)return;
    setPage(result);setFailed(false);
   }catch(error){
    if(!live||!active||n!==generation)return;
    setPage(undefined);setFailed(true);
    if(error instanceof ServiceError&&[401,403,404].includes(error.status)){setThread(undefined);return}
   }
   if(live&&active&&before===undefined)timer=setTimeout(()=>void load(),8000);
  }
  const sub=AppState.addEventListener('change',state=>{
   active=state==='active';generation++;if(timer)clearTimeout(timer);setPage(undefined);setThread(undefined);
   if(active)void load();
  });
  if(active)void load();
  return ()=>{live=false;generation++;sub.remove();if(timer)clearTimeout(timer)};
 },[client,session,storeId,before,revision]);
 return <Stack testID="store-inquiry-inbox" gap="lg">
  <SectionTitle>صندوق المحادثات</SectionTitle>
  <InquiryNotifications client={client} session={session} storeId={storeId} busy={busy} onOpen={(_,id)=>setThread(id)}/>
  {thread!==undefined?<Card gap="sm">
   <Button variant="ghost" onPress={()=>{setThread(undefined);setRevision(n=>n+1)}}>العودة إلى المحادثات</Button>
   <Body emphasis="strong">استفسار رقم {thread}</Body>
   <StoreInquiry client={client} session={session} storeId={storeId} thread={thread}/>
  </Card>:<Card gap="sm">
   <Body emphasis="strong">محادثات المتجر والطلبات</Body>
   {failed?<Body role="alert" color="warning">تعذّر تحميل المحادثات.</Body>:!page?<Body role="status">جارٍ تحميل المحادثات…</Body>:
    !page.items.length?<Body color="muted">لا توجد محادثات بعد.</Body>:page.items.map(item=>
     <Button key={`${item.kind}:${item.id}`} variant={item.unread?'tonal':'secondary'} disabled={busy}
      onPress={()=>item.kind==='order'?onOrder(item.id):setThread(item.id)}>
      {item.unread?'غير مقروء · ':''}{item.kind==='order'?'طلب':'استفسار'} {item.id} · {date(item.sentAt)} · {item.body}
     </Button>)}
   <Row gap="sm" flexWrap="wrap">
    <Button variant="ghost" onPress={()=>setRevision(n=>n+1)}>تحديث الاستفسارات</Button>
    {back.length?<Button variant="ghost" onPress={()=>{setPage(undefined);setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الأحدث</Button>:null}
    {page?.more?<Button onPress={()=>{const last=page.items.at(-1)?.latestId;if(last){setPage(undefined);setBack(v=>[...v,before]);setBefore(last)}}}>الأقدم</Button>:null}
   </Row>
  </Card>}
 </Stack>;
}
