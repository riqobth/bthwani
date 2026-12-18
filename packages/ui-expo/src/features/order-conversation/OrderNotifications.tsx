import {useEffect,useState} from 'react';
import type {Session,OrderMessageNotifications,OrderMessageHistory} from '@bthwani/api-client';
import {useProductDateTime} from '../../date-time/provider';
import {Body,Button,Row,Stack} from '../../components';
import type {Client} from '../delivery-board';

type Props={
 client:Client;session:Session;storeId?:number;onOpen:(id:number)=>void;busy?:boolean;
};
export function OrderNotifications(props:Props){
 const formatDate=useProductDateTime();
 return <Stack gap="sm"><UnreadOrderNotifications {...props}/><NotificationHistory {...props} formatDate={formatDate}/></Stack>;
}
function UnreadOrderNotifications({client,session,storeId,onOpen,busy=false}:Props){
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0);
 const [read,setRead]=useState<{key:string;page:OrderMessageNotifications|'unavailable'}>();
 const key=String(before??'newest')+':'+version;
 const page=read?.key===key?read.page:undefined;
 useEffect(()=>{
  let live=true;
  let timer:ReturnType<typeof setTimeout>|undefined;
  async function load(){
   try{
    const result=await client.messageNotifications(session,storeId,before);
    if(!live)return;
    setRead({key,page:result});
   }catch{
    if(!live)return;
    setRead({key,page:'unavailable'});
   }
   if(live&&before===undefined)timer=setTimeout(()=>void load(),12000);
  }
  void load();
  return ()=>{live=false;if(timer!==undefined)clearTimeout(timer)};
 },[client,session,storeId,before,key]);
 if(page===undefined)return null;
 if(page==='unavailable')return <Stack gap="xs">
  <Body align="right" role="alert" color="warning">تعذّر تحميل إشعارات الرسائل.</Body>
  <Button variant="ghost" onPress={()=>setVersion(n=>n+1)}>إعادة قراءة الإشعارات</Button>
 </Stack>;
 if(!page.items.length&&!back.length)return null;
 return <Stack gap="sm" testID="order-message-notifications">
  <Body align="right" emphasis="strong">رسائل الطلبات غير المقروءة</Body>
  {page.items.map(item=><Button key={item.orderId} variant="tonal" disabled={busy} onPress={()=>onOpen(item.orderId)}>
   طلب رقم {item.orderId} · رسائل غير مقروءة {item.count}
  </Button>)}
  <Row gap="sm" flexWrap="wrap">
   {back.length?<Button variant="ghost" onPress={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الإشعارات الأحدث</Button>:null}
   {page.more?<Button onPress={()=>{const last=page.items.at(-1)?.latestId;if(last!==undefined){setBack(v=>[...v,before]);setBefore(last)}}}>الإشعارات الأقدم</Button>:null}
  </Row>
 </Stack>;
}

function NotificationHistory({client,session,storeId,onOpen,busy=false,formatDate}:Props & {formatDate:(value:string)=>string}){
 const [open,setOpen]=useState(false);
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0);
 const [read,setRead]=useState<{key:string;page:OrderMessageHistory|'unavailable'}>();
 const key=String(before??'newest')+':'+version;
 const page=read?.key===key?read.page:undefined;
 useEffect(()=>{
  if(!open)return;
  let live=true;
  void client.messageHistory(session,storeId,before).then(
   result=>{if(live)setRead({key,page:result})},
   ()=>{if(live)setRead({key,page:'unavailable'})}
  );
  return ()=>{live=false};
 },[open,client,session,storeId,before,key]);
 return <Stack gap="sm" testID="order-notification-history">
  <Button variant="ghost" expanded={open} onPress={()=>{
   setOpen(v=>!v);setBefore(undefined);setBack([]);setVersion(n=>n+1);
  }}>{open?'إغلاق سجل إشعارات الرسائل':'سجل إشعارات الرسائل'}</Button>
  {open?<>
   {page===undefined?<Body role="status" align="right">جارٍ تحميل السجل…</Body>:
    page==='unavailable'?<Body role="alert" color="warning" align="right">تعذّر تحميل سجل الإشعارات.</Body>:
    !page.items.length?<Body align="right">لا توجد إشعارات رسائل في السجل.</Body>:
    page.items.map(item=><Button key={item.id} variant={item.read?'secondary':'tonal'} disabled={busy} onPress={()=>onOpen(item.orderId)}>
     { `طلب رقم ${item.orderId} · ${item.read?'مقروءة':'غير مقروءة'} · ${formatDate(item.sentAt)}` }
    </Button>)}
   <Row gap="sm" flexWrap="wrap">
    <Button variant="ghost" onPress={()=>setVersion(n=>n+1)}>تحديث السجل</Button>
    {back.length?<Button variant="ghost" onPress={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الإشعارات الأحدث</Button>:null}
    {page&&page!=='unavailable'&&page.more?<Button onPress={()=>{
     const last=page.items.at(-1)?.id;
     if(last!==undefined){setBack(v=>[...v,before]);setBefore(last)}
    }}>الإشعارات الأقدم</Button>:null}
   </Row>
  </>:null}
 </Stack>;
}
