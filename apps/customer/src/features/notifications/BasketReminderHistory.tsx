import {useCallback,useEffect,useLayoutEffect,useRef,useState} from 'react';
import {AppState} from 'react-native';
import {ServiceError,type BasketReminderItem,type ProductClient,type Session} from '@bthwani/api-client';
import {Badge,Body,Button,Card,EmptyState,Row,Skeleton,Stack} from '@bthwani/ui/components';
import {useProductDateTime} from '@bthwani/ui/date-time';
import {useNotificationRead} from '@bthwani/ui/notification-read';

type Props={client:ProductClient;session:Session;onOpen:(items:BasketReminderItem[],id:number)=>void;busy?:boolean;refresh?:number;embedded?:boolean};
export function BasketReminderHistory(props:Props){
 const identity=props.client.context(props.session);
 return identity?<History key={identity} {...props}/>:null;
}
function History({client,session,onOpen,busy=false,refresh=0,embedded=false}:Props){
 const date=useProductDateTime();
 const [expanded,setOpen]=useState(false);
 const open=embedded||expanded;
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [revision,setRevision]=useState(0);
 const [writing,setWriting]=useState(false);
 const [error,setError]=useState('');
 const epoch=useRef(0),active=useRef(true),write=useRef<symbol|null>(null);
 const read=useCallback(()=>client.basketReminderHistory(session,before),[client,session,before]);
 const result=useNotificationRead(read,`${refresh}:${revision}`,open);
 const page=result?.kind==='ready'?result.value:undefined;
 useLayoutEffect(()=>{
  active.current=AppState.currentState!=='background'&&AppState.currentState!=='inactive';
  const sub=AppState.addEventListener('change',state=>{
   active.current=state==='active';epoch.current++;write.current=null;setWriting(false);setError('');
  });
  return ()=>{active.current=false;epoch.current++;write.current=null;sub.remove()};
 },[]);
 useEffect(()=>{void read;void refresh;epoch.current++;write.current=null;setWriting(false);setError('')},[read,refresh]);
 async function openReminder(id:number){
  if(write.current||busy||!active.current)return;
  const operation=Symbol(),current=epoch.current;write.current=operation;setWriting(true);setError('');
  const valid=()=>active.current&&current===epoch.current&&write.current===operation;
  try{
   // Reading the receipt rechecks ownership and marks it read before opening.
   const receipt=await client.readBasketReminder(session,id);
   if(!valid())return;
   onOpen(receipt.items,receipt.id);setRevision(n=>n+1);
  }catch(error){
   if(!valid())return;
   setError(error instanceof ServiceError&&[401,403,404].includes(error.status)
    ?'لم يعد التذكير متاحًا لهذا الحساب.':'لم يتأكد فتح التذكير. أعد المحاولة.');
   setRevision(n=>n+1);
  }finally{if(write.current===operation){write.current=null;setWriting(false)}}
 }
 function toggle(){
  epoch.current++;write.current=null;setWriting(false);setError('');
  setOpen(v=>!v);setBefore(undefined);setBack([]);setRevision(n=>n+1);
 }
 return <Card padding="md" gap="sm" testID="basket-reminder-history">
  {!embedded?<Button variant="ghost" expanded={open} disabled={busy||writing} onPress={toggle}>
   {open?'إغلاق سجل تذكيرات السلة':'سجل تذكيرات السلة'}
  </Button>:null}
  {open?<Stack gap="sm">
   {error?<Body role="alert">{error}</Body>:null}
   {result?.kind==='unavailable'?<Body role="alert">{result.denied?'لم يعد السجل متاحًا لهذا الحساب.':'تعذّر تحميل سجل التذكيرات.'}</Body>:
    !page?<Skeleton height={38} radius="control"/>:
    !page.items.length?<EmptyState title="لا توجد تذكيرات سلة في السجل."/>:
    page.items.map(item=><Row key={item.id} gap="sm" alignItems="center" flexWrap="wrap">
     <Button flex={1} variant={item.read?'secondary':'tonal'} disabled={busy||writing} onPress={()=>void openReminder(item.id)}>
      فتح السلة المذكّرة · {date(item.deliveredAt??item.dueAt)}
     </Button>
     <Badge tone={item.read?'neutral':'accent'}>{item.read?'مقروء':'جديد'}</Badge>
    </Row>)}
   <Row gap="sm" flexWrap="wrap">
    <Button variant="ghost" disabled={busy||writing} onPress={()=>setRevision(n=>n+1)}>تحديث السجل</Button>
    {back.length?<Button variant="ghost" disabled={busy||writing} onPress={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الأحدث</Button>:null}
    {page?.more?<Button disabled={busy||writing} onPress={()=>{setBack(v=>[...v,before]);setBefore(page.items.at(-1)?.id)}}>الأقدم</Button>:null}
   </Row>
  </Stack>:null}
 </Card>;
}
