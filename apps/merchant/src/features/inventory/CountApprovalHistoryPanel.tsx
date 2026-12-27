import { useProductDateTime } from '@bthwani/ui-expo/date-time';
import type { CountApprovalHistory } from '@bthwani/api-client';
import { Banner, Body, Button, Card, Stack } from '@bthwani/ui-expo/components';
import { useEffect, useRef, useState } from 'react';
import type { StockCountActions } from './contracts';

export function CountApprovalHistoryPanel({itemId,stockId,read,busy}:{itemId:number;stockId:string;read:StockCountActions['history'];busy:boolean}){
 const formatDate=useProductDateTime();
 const [entries,setEntries]=useState<CountApprovalHistory['entries']|null>(null);
 const [next,setNext]=useState<string|null>(null);
 const [failed,setFailed]=useState(false);
 const [loading,setLoading]=useState(false);
 const active=useRef(false);
 const locked=useRef(false);
 useEffect(()=>{active.current=true;return()=>{active.current=false}},[]);
 async function load(before?:string){
  if(locked.current)return;
  locked.current=true;setLoading(true);setFailed(false);
  try{
   const page=await read(itemId,stockId,before);
   if(!active.current)return;
   if(!page){setFailed(true);return}
   setEntries(old=>before&&old?[...old,...page.entries]:page.entries);
   setNext(page.next);
  }catch{if(active.current)setFailed(true)}
  finally{locked.current=false;if(active.current)setLoading(false)}
 }
 return <Card gap="sm" padding="md" testID={'count-approvals-'+stockId}>
  <Body emphasis="strong">سجل اعتمادات الجرد</Body>
  {entries===null?<Button disabled={busy||loading} onPress={()=>load()}>عرض سجل اعتمادات الجرد</Button>:<>
   {entries.length===0?<Body>لا توجد اعتمادات جرد مسجلة لهذا الرصيد.</Body>:entries.map(e=>
    <Stack key={e.requestId} gap="sm">
     <Body>المتوقع {e.expectedQty} · الفعلي {e.physicalQty} · الفرق {e.differenceQty} {e.unit}</Body>
     <Body>السبب: {e.reason}{e.lotCode?' · الدفعة: '+e.lotCode:''}</Body>
     <Body>اعتمد مالك المتجر ({e.approvedBy}) · {formatDate(e.recordedAt)}</Body>
    </Stack>)}
   {next?<Button disabled={busy||loading} onPress={()=>load(next)}>عرض اعتمادات أقدم</Button>:null}
   <Button disabled={busy||loading} onPress={()=>load()}>تحديث سجل اعتمادات الجرد</Button>
  </>}
  {failed?<Banner tone="warning" role="alert">تعذّر عرض سجل الاعتمادات. أعد المحاولة من نفس الزر.</Banner>:null}
 </Card>
}
