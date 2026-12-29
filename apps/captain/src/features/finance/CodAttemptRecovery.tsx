import {useEffect,useState} from 'react';
import {formatMoney,isDefiniteWriteRejection,type ProductClient,type Session} from '@bthwani/api-client';
import {Banner,Body,Button,Card,SectionTitle,Stack} from '@bthwani/ui/components';
import {codStorageKey,readCodAttempts,removeCodAttempt,type CodAttempt} from './cod-attempts';
import {submitCodAttempt} from './CodCollectionForm';

export function CodAttemptRecovery({client,session,pendingIds,revision,onSaved}:{
 client:ProductClient;session:Session;pendingIds:number[];revision:unknown;onSaved:()=>Promise<void>;
}){
 const key=codStorageKey(client.context(session));
 const [attempts,setAttempts]=useState<Record<string,CodAttempt>>({});
 const [error,setError]=useState(false);
 const [retry,setRetry]=useState(0);
 const [busy,setBusy]=useState<number|null>(null);
 const [message,setMessage]=useState('');
 useEffect(()=>{
  void revision;void retry;
  let live=true;
  setAttempts({});setError(false);
  if(!key){setError(true);return}
  void readCodAttempts(key).then(a=>{if(live)setAttempts(a)},()=>{if(live)setError(true)});
  return ()=>{live=false};
 },[key,revision,retry]);
 async function recover(id:number,attempt:CodAttempt){
  if(!key||busy!==null)return;
  setBusy(id);setMessage('');
  try{
   await submitCodAttempt(client,session,id,attempt);
   await removeCodAttempt(key,id,attempt);
   setMessage('تأكدت نتيجة المحاولة المحفوظة.');
   await onSaved();
  }catch(e){
   if(isDefiniteWriteRejection(e)&&[400,409].includes(e.status)){
    await removeCodAttempt(key,id,attempt);
    setMessage('تعذّر قبول المحاولة بالحالة الحالية. حدّث العهدة وراجع الطلب.');
    await onSaved();
   }else setMessage('لم تتأكد النتيجة. أعد التحقق من المحاولة نفسها أو تواصل مع الدعم.');
  }finally{setBusy(null);setRetry(n=>n+1)}
 }
 const entries=Object.entries(attempts).filter(([id])=>!pendingIds.includes(Number(id)));
 if(!error&&!entries.length&&!message)return null;
 return <Stack gap="sm">
  {message?<Banner tone="warning" role="status">{message}</Banner>:null}
  {error?<><Banner tone="warning">تعذّر قراءة المحاولات المحفوظة.</Banner><Button variant="ghost" onPress={()=>setRetry(n=>n+1)}>إعادة التحقق</Button></>:null}
  {entries.length?<SectionTitle>استعادة محاولات التحصيل</SectionTitle>:null}
  {entries.map(([id,a])=><Card key={id} gap="xs" padding="lg">
   <Body emphasis="strong">{'طلب #'+id}</Body>
   <Body>{'محاولة محفوظة بمبلغ '+formatMoney(a.netCashMinor,a.currency)}</Body>
   <Button disabled={busy!==null} onPress={()=>void recover(Number(id),a)}>التحقق من المحاولة نفسها</Button>
  </Card>)}
 </Stack>;
}
