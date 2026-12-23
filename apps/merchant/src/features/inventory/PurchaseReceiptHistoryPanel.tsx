import {useProductDateTime} from '@bthwani/ui-expo/date-time';
import type {PurchaseReceiptHistoryEntry} from '@bthwani/api-client';
import {Banner,Body,Button,Stack} from '@bthwani/ui-expo/components';
import {useEffect,useRef,useState} from 'react';

export function PurchaseReceiptHistoryPanel({orderId,read,busy}:{orderId:string;read:(orderId:string,before?:string)=>Promise<PurchaseReceiptHistoryEntry[]>;busy:boolean}){
 const formatDate=useProductDateTime();
 const [rows,setRows]=useState<PurchaseReceiptHistoryEntry[]|null>(null);
 const [failed,setFailed]=useState(false),[loading,setLoading]=useState(false),[more,setMore]=useState(false);
 const active=useRef(false),lock=useRef(false);
 useEffect(()=>{active.current=true;return()=>{active.current=false}},[]);
 async function load(before?:string){
  if(lock.current)return;
  lock.current=true;setLoading(true);setFailed(false);
  try{
   const page=await read(orderId,before);
   if(active.current){setRows(old=>before&&old?[...old,...page]:page);setMore(page.length===100)}
  }catch{if(active.current)setFailed(true)}
  finally{lock.current=false;if(active.current)setLoading(false)}
 }
 return <Stack gap="xs" testID={'purchase-receipts-'+orderId}>
  <Button variant="ghost" disabled={busy||loading} onPress={()=>load()}>{rows?'تحديث سجل الاستلامات':'سجل الاستلامات'}</Button>
  {rows&&!rows.length?<Body>لا توجد استلامات مسجلة لهذا الأمر.</Body>:null}
  {rows?.map(r=><Stack key={r.requestId} gap="xs">
   <Body>{r.quantity} {r.unit} · {r.reference} · {r.branchName??'الرصيد المركزي'}</Body>
   {r.lotCode?<Body>الدفعة: {r.lotCode} · {r.expiresOn??'دون صلاحية محددة'}</Body>:null}
   <Body>{formatDate(r.recordedAt)}</Body>
  </Stack>)}
  {more&&rows?.length?<Button variant="ghost" disabled={busy||loading} onPress={()=>load(rows.at(-1)?.requestId)}>استلامات أقدم</Button>:null}
  {failed?<Banner tone="warning" role="alert">تعذّر عرض سجل الاستلامات. أعد المحاولة.</Banner>:null}
 </Stack>;
}
