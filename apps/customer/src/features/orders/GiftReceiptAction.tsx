import {useEffect,useRef,useState} from 'react';
import {Platform,Share} from 'react-native';
import type {ProductClient,Session} from '@bthwani/api-client';
import {Body,Button,Stack} from '@bthwani/ui/components';
import {giftReceiptText} from './gift-receipt-text';

export function GiftReceiptAction({client,session,id}:{client:ProductClient;session:Session;id:number}){
 const [busy,setBusy]=useState(false);
 const [message,setMessage]=useState('');
 const generation=useRef(0);
 // biome-ignore lint/correctness/useExhaustiveDependencies: A changed session or order invalidates an in-flight share.
 useEffect(()=>{
  generation.current++;setBusy(false);setMessage('');
  return ()=>{generation.current++};
 },[client,session,id]);
 async function share(){
  if(busy)return;
  const current=generation.current;
  setBusy(true);setMessage('');
  try{
   const order=await client.customerOrderByID(session,id,true,true);
   if(current!==generation.current)return;
   const text=order?.gift&&order.giftReceiptAvailable?giftReceiptText(order,order.gift.message):null;
   if(!text){setMessage('إيصال الهدية غير متاح لحالة الطلب الحالية.');return}
   if(Platform.OS==='web'){
    const url=URL.createObjectURL(new Blob(['\uFEFF',text],{type:'text/plain;charset=utf-8'}));
    try{
     const link=document.createElement('a');
     link.href=url;link.download='bthwani-gift.txt';document.body.appendChild(link);link.click();link.remove();
    }finally{setTimeout(()=>URL.revokeObjectURL(url),1000)}
   }else await Share.share({message:text});
  }catch{
   if(current===generation.current)setMessage('تعذّر تجهيز إيصال الهدية. أعد المحاولة.');
  }finally{if(current===generation.current)setBusy(false)}
 }
 return <Stack gap="xs">
  <Body color="muted">يتضمن إيصال الهدية الأصناف والكميات والرسالة الاختيارية دون أسعار أو بيانات الدفع.</Body>
  <Button variant="secondary" disabled={busy} onPress={()=>void share()}>
   {Platform.OS==='web'?'تنزيل إيصال الهدية':'مشاركة إيصال الهدية'}
  </Button>
  {message?<Body role="status" color="warning">{message}</Body>:null}
 </Stack>;
}
