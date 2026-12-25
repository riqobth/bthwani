import {Alert,Button,Card,Descriptions,Space,Tag} from 'antd';
import {useEffect,useRef,useState} from 'react';
import {ServiceError,type LedgerEntryReconciliation,type Session,type productClient} from '@bthwani/api-client';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

export function EntryReconciliationPanel({id,client,session,onUnauthorized,onForbidden,onClose}:{
 id:number;client:ReturnType<typeof productClient>;session:Session;onUnauthorized:()=>void;onForbidden:()=>void;onClose:()=>void;
}){
 const {handle:handleScopedError}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const panel=useRef<HTMLDivElement>(null);
 const [attempt,setAttempt]=useState(0);
 const [snapshot,setSnapshot]=useState<{attempt:number;value:LedgerEntryReconciliation}>();
 const [failed,setFailed]=useState(false);
 const [denied,setDenied]=useState(false);
 useEffect(()=>{panel.current?.focus()},[]);
 useEffect(()=>{
  let active=true;
  void client.operatorLedgerEntryReconciliation(session,id).then(value=>{
   if(active){setDenied(false);setSnapshot({attempt,value});}
  }).catch((e:unknown)=>{
   if(!active)return;
   setSnapshot(undefined);
   setFailed(true);
   if(e instanceof ServiceError&&(e.status===401||e.status===403)){
    if(e.status===403)setDenied(true);
    handleScopedError(e);
   }
  });
  return ()=>{active=false};
 },[client,session,id,attempt,handleScopedError]);
 const result=snapshot?.attempt===attempt?snapshot.value:undefined;
 const labels:Record<LedgerEntryReconciliation['status'],string>={
  balanced:'القيد متوازن',unbalanced:'القيد غير متوازن',currency_mismatch:'اختلاف عملة الحركات',missing_postings:'حركات القيد غير مكتملة'
 };
 return <section ref={panel} tabIndex={-1} aria-label="مطابقة القيد"><Card title={`مطابقة القيد رقم ${id}`} extra={<Button onClick={onClose}>إغلاق</Button>}>
  <Space orientation="vertical" style={{width:'100%'}}>
   {!result&&!failed?<Alert type="info" title="جارٍ قراءة حركات القيد…"/>:null}
   {failed?<Alert type="warning" title={denied?'لا تتوفر صلاحية مطابقة هذا القيد.':'تعذّر التحقق من القيد. أعد المحاولة.'}/>:null}
   {result&&!failed?<><Tag color={result.status==='balanced'?'success':'warning'}>{labels[result.status]}</Tag>
    <Descriptions column={1} size="small" items={[
     {key:'currency',label:'العملة',children:result.currency},
     {key:'debit',label:'مجموع الحركات السالبة بالوحدة الصغرى',children:BigInt(result.debitMinor).toLocaleString('ar')},
     {key:'credit',label:'مجموع الحركات الموجبة بالوحدة الصغرى',children:BigInt(result.creditMinor).toLocaleString('ar')},
     {key:'count',label:'عدد الحركات',children:result.postingCount},
     {key:'mismatch',label:'حركات بعملة مختلفة',children:result.currencyMismatchCount}
    ]}/></>:null}
   <Button disabled={!result&&!failed} onClick={()=>{setFailed(false);setDenied(false);setAttempt(n=>n+1)}}>{failed?'إعادة المحاولة':'تحديث المطابقة'}</Button>
  </Space>
 </Card></section>;
}
