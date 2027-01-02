import Feather from '@expo/vector-icons/Feather';
import {useEffect,useState} from 'react';
import {AppState,Pressable,View} from 'react-native';
import {radii,spacing} from '@bthwani/design-system';
import {ServiceError,type StoreConversations,type ProductClient,type Session} from '@bthwani/api-client';
import {Badge,Body,Button,Card,Row,Stack,SectionTitle} from '@bthwani/ui/components';
import {StoreInquiry,InquiryNotifications} from '@bthwani/ui/store-inquiry';
import {useProductDateTime} from '@bthwani/ui/date-time';
import {useDesignTheme} from '@bthwani/ui/theme';

export function StoreInquiryInbox({client,session,storeId,onOrder,busy,initialThread}:{client:ProductClient;session:Session;storeId:number;onOrder:(id:number)=>void;busy:boolean;initialThread?:number}){
 const scope=client.context(session);
 if(!scope)return null;
 return <Inbox key={[scope,storeId,initialThread??'none'].join(':')} client={client} session={session} storeId={storeId} onOrder={onOrder} busy={busy} initialThread={initialThread}/>;
}

function Inbox({client,session,storeId,onOrder,busy,initialThread}:{client:ProductClient;session:Session;storeId:number;onOrder:(id:number)=>void;busy:boolean;initialThread?:number}){
 const t=useDesignTheme();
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
 return <Stack testID="store-inquiry-inbox" gap="md">
  <Row alignItems="center" justifyContent="space-between" gap="sm">
   <Row alignItems="center" gap="xs">
    <SectionTitle>المحادثات</SectionTitle>
    {page?.items.filter(i=>i.unread).length?<Badge tone="accent">{page.items.filter(i=>i.unread).length}</Badge>:null}
   </Row>
   <Button compact variant="secondary" disabled={busy} onPress={()=>setRevision(n=>n+1)}>تحديث</Button>
  </Row>
  <InquiryNotifications client={client} session={session} storeId={storeId} busy={busy} onOpen={(_,id)=>setThread(id)}/>
  {thread!==undefined?<Card gap="sm">
   <Button compact variant="secondary" onPress={()=>{setThread(undefined);setRevision(n=>n+1)}}>العودة إلى المحادثات</Button>
   <Body emphasis="strong">استفسار رقم {thread}</Body>
   <StoreInquiry client={client} session={session} storeId={storeId} thread={thread}/>
  </Card>:<Card padding="sm" gap="xs">
   {failed?<Body role="alert" color="warning">تعذّر تحميل المحادثات.</Body>:!page?<Body role="status">جارٍ تحميل المحادثات…</Body>:
    !page.items.length?<Body color="muted">لا توجد محادثات بعد.</Body>:page.items.map((item,idx)=>
     <Pressable key={`${item.kind}:${item.id}`} accessibilityRole="button" disabled={busy}
      onPress={()=>item.kind==='order'?onOrder(item.id):setThread(item.id)}
      style={({pressed})=>({flexDirection:'row',alignItems:'center',gap:spacing.sm,padding:spacing.sm,
       borderRadius:radii.medium,borderTopWidth:idx>0?1:0,borderTopColor:t.border,
       backgroundColor:pressed?t.tint:'transparent'})}>
      <View style={{width:38,height:38,borderRadius:radii.pill,backgroundColor:item.unread?t.tint:t.canvas,alignItems:'center',justifyContent:'center'}}>
       <Feather name={item.kind==='order'?'shopping-bag':'message-circle'} size={17} color={item.unread?t.accent:t.muted}/>
       {item.unread?<View style={{position:'absolute',top:0,end:0,width:9,height:9,borderRadius:5,backgroundColor:t.action}}/>:null}
      </View>
      <Stack flex={1} gap="xxs">
       <Row alignItems="center" justifyContent="space-between" gap="xs">
        <Body emphasis="strong">{`${item.kind==='order'?'طلب':'استفسار'} #${item.id}`}</Body>
        <Body size="caption" color="muted">{date(item.sentAt)}</Body>
       </Row>
       <Body size="caption" color={item.unread?'text':'muted'}>{item.body}</Body>
      </Stack>
      <Feather name="chevron-left" size={16} color={t.muted}/>
     </Pressable>)}
   {back.length||page?.more?<Row gap="sm" flexWrap="wrap">
    {back.length?<Button flex={1} compact variant="secondary" onPress={()=>{setPage(undefined);setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الأحدث</Button>:null}
    {page?.more?<Button flex={1} compact variant="secondary" onPress={()=>{const last=page.items.at(-1)?.latestId;if(last){setPage(undefined);setBack(v=>[...v,before]);setBefore(last)}}}>الأقدم</Button>:null}
   </Row>:null}
  </Card>}
 </Stack>;
}
