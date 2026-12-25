import {Alert,Button,Card,Descriptions,Space,Tag} from 'antd';
import {useEffect,useRef,useState} from 'react';
import {ServiceError,type LedgerAccountReconciliation,type Session,type productClient} from '@bthwani/api-client';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

export function AccountReconciliationPanel({id,client,session,onUnauthorized,onForbidden,onClose}:{
 id:number;client:ReturnType<typeof productClient>;session:Session;
 onUnauthorized:()=>void;onForbidden:()=>void;onClose:()=>void;
}){
 const {handle:handleScopedError}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const panel=useRef<HTMLDivElement>(null);
 useEffect(()=>{panel.current?.focus()},[]);
 const [attempt,setAttempt]=useState(0);
 const [snapshot,setSnapshot]=useState<{attempt:number;value:LedgerAccountReconciliation}|null>(null);
 const result=snapshot?.attempt===attempt?snapshot.value:null;
 const [failed,setFailed]=useState(false);
 const [denied,setDenied]=useState(false);
 const [loading,setLoading]=useState(true);
 useEffect(()=>{
  let active=true;
  void client.operatorLedgerAccountReconciliation(session,id).then(value=>{
   if(active){setDenied(false);setSnapshot({attempt,value});}
  }).catch((error:unknown)=>{
   if(!active)return;
   setSnapshot(null);
   setFailed(true);
   if(error instanceof ServiceError&&(error.status===401||error.status===403)){
    if(error.status===403)setDenied(true);
    handleScopedError(error);
   }
  }).finally(()=>{if(active)setLoading(false)});
  return ()=>{active=false};
 },[client,session,id,attempt,handleScopedError]);
 const refresh=()=>{setSnapshot(null);setFailed(false);setDenied(false);setLoading(true);setAttempt(n=>n+1)};
 const amount=(v:string)=>BigInt(v).toLocaleString('ar');
 return <section ref={panel} tabIndex={-1} aria-label="مطابقة الحساب"><Card title={`مطابقة الحساب رقم ${id}`} extra={<Button onClick={onClose}>إغلاق</Button>}>
  <Space orientation="vertical" style={{width:'100%'}}>
   {loading?<Alert type="info" title="جارٍ قراءة القيود…"/>:null}
   {failed?<Alert type="warning" title={denied?'لا تتوفر صلاحية مطابقة هذا الحساب.':'تعذّر التحقق من الحساب. أعد المحاولة.'}/>:null}
   {result&&!loading&&!failed?<>
    <Tag color={result.status==='matched'?'success':'warning'}>
     {result.status==='matched'?'الرصيد مطابق':result.status==='currency_mismatch'?'اختلاف في عملة القيود':'فرق في الرصيد'}
    </Tag>
    <Descriptions column={1} size="small" items={[
     {key:'currency',label:'العملة',children:result.currency},
     {key:'recorded',label:'الرصيد المسجل بالوحدة الصغرى',children:amount(result.recordedMinor)},
     {key:'posted',label:'مجموع الحركات بالعملة نفسها',children:amount(result.postedMinor)},
     {key:'difference',label:'الفرق بالوحدة الصغرى',children:amount(result.differenceMinor)},
     {key:'mismatches',label:'حركات بعملة مختلفة',children:amount(result.currencyMismatchCount)},
    ]}/>
   </>:null}
   <Button disabled={loading} onClick={refresh}>{failed?'إعادة المحاولة':'تحديث المطابقة'}</Button>
  </Space>
 </Card></section>;
}
