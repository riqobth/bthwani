import {useEffect,useState} from 'react';
import {Alert,Button,Checkbox,Form,Input,Select,Space,Typography} from 'antd';
import {
 ServiceError,type productClient,type Session,type ShoppingRequest,type ShoppingPurchaseRecord,
 type ShoppingPurchaseIntentInput,type ShoppingPurchaseOutcomeInput,
} from '@bthwani/api-client';

type Props={
 client:ReturnType<typeof productClient>;session:Session;scope:string;row:ShoppingRequest;disabled:boolean;
 capture:()=>()=>boolean;handle:(error:unknown)=>boolean;refresh:()=>Promise<void>;
};
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
type Intent=ShoppingPurchaseIntentInput;
function storageKey(scope:string,id:number){
 if(!/^[a-f0-9]{64}$/.test(scope)||!Number.isSafeInteger(id)||id<1)throw new Error('Invalid scope');
 return 'bthwani.shopping-intent.v1.'+scope+'.'+id;
}
function saved(key:string):Intent|undefined{
 const raw=localStorage.getItem(key);
 if(!raw)return;
 const value:unknown=JSON.parse(raw);
 if(!value||typeof value!=='object'||!('revision' in value)||!('commandId' in value)||
  !Number.isSafeInteger(value.revision)||Number(value.revision)<1||typeof value.commandId!=='string'||
  !uuid.test(value.commandId)||value.commandId==='00000000-0000-0000-0000-000000000000')throw new Error('Invalid checkpoint');
 return value as Intent;
}

// Records the intent and verified outcome only. No external purchase is executed here.
export function ShoppingPurchaseActions({client,session,scope,row,disabled,capture,handle,refresh}:Props){
 const [open,setOpen]=useState(false),[busy,setBusy]=useState(false),[notice,setNotice]=useState('');
 const [purchase,setPurchase]=useState<ShoppingPurchaseRecord>(),[intent,setIntent]=useState<Intent>();
 const [outcome,setOutcome]=useState<ShoppingPurchaseOutcomeInput['outcome']>('unknown');
 const [evidence,setEvidence]=useState(''),[reviewed,setReviewed]=useState(false);
 const [pending,setPending]=useState<ShoppingPurchaseOutcomeInput>();
 const key=storageKey(scope,row.id);
 useEffect(()=>{
  try{
   const checkpoint=saved(key);
   if(checkpoint&&checkpoint.revision===row.revision&&row.state==='accepted')setIntent(checkpoint);
   else if(checkpoint&&checkpoint.revision<row.revision)localStorage.removeItem(key);
  }catch{setNotice('تعذر قراءة سجل محاولة الشراء المحفوظ على هذا الجهاز.');}
 },[key,row.revision,row.state]);
 async function inspect(){
  const current=capture();setBusy(true);setNotice('');
  try{
   const p=await client.operatorShoppingPurchase(session,row.id);
   if(current())setPurchase(p);
  }catch(e){if(current()){handle(e);setNotice('تعذر التحقق من محاولة الشراء. حدّث الحالة قبل المتابعة.');}}
  finally{if(current())setBusy(false);}
 }
 function show(){
  setOpen(true);
  if(row.state!=='accepted')void inspect();
 }
 async function begin(){
  if(busy||disabled)return;
  const current=capture();let command:Intent;
  try{
   const previous=saved(key);
   if(previous&&previous.revision!==row.revision)throw new Error('Checkpoint changed');
   command=previous??{revision:row.revision,commandId:crypto.randomUUID()};
   localStorage.setItem(key,JSON.stringify(command));setIntent(command);
  }catch{setNotice('تعذر حفظ معرّف المحاولة على هذا الجهاز. لم يُرسل الطلب.');return;}
  setBusy(true);setNotice('');
  try{
   await client.beginShoppingPurchase(session,row.id,command);
   if(!current())return;
   setNotice('سُجلت نية الشراء. لم ينفذ النظام شراءً خارجيًا.');
   await refresh();
  }catch(e){
   if(!current())return;
   handle(e);
   if(e instanceof ServiceError&&e.status===409){
    try{localStorage.removeItem(key);}catch{}
    setIntent(undefined);setNotice('تغيّر الطلب أو انتهت صلاحية العرض. راجع العرض الحالي قبل المتابعة.');
    await refresh();return;
   }
   if(e instanceof ServiceError&&[400,401,403].includes(e.status)){
    setNotice('تعذر تسجيل النية. تحقق من صلاحيتك وحالة الطلب.');return;
   }
   try{
    const p=await client.operatorShoppingPurchase(session,row.id);
    if(!current())return;
    if(p.commandId===command.commandId){setPurchase(p);setNotice('تم التحقق من تسجيل النية.');await refresh();}
    else{setNotice('سجل مشغّل آخر محاولة مختلفة. راجع الحالة الحالية.');await refresh();}
   }catch{if(current())setNotice('لم تتأكد النتيجة. أعد إرسال النية نفسها أو حدّث الحالة.');}
  }finally{if(current())setBusy(false);}
 }
 async function send(input:ShoppingPurchaseOutcomeInput){
  if(busy||disabled)return;
  const current=capture();setBusy(true);setNotice('');setPending(input);
  try{
   await client.recordShoppingPurchaseOutcome(session,row.id,input);
   if(!current())return;
   setPending(undefined);setReviewed(false);setEvidence('');setNotice('تم تسجيل النتيجة.');await refresh();
  }catch(e){
   if(!current())return;
   handle(e);
   if(e instanceof ServiceError&&[400,401,403,409].includes(e.status)){
    setPending(undefined);setReviewed(false);setNotice('رُفضت النتيجة. راجع الحالة والدليل قبل المتابعة.');
    await refresh();return;
   }
   try{
    const p=await client.operatorShoppingPurchase(session,row.id);
    if(!current())return;
    const same=p.commandId===input.commandId&&p.status===input.outcome&&
     p.externalRef===(input.externalRef??null)&&p.diagnosticCode===(input.diagnosticCode??null);
    setPurchase(p);
    if(same){setPending(undefined);setNotice('تم التحقق من النتيجة المحفوظة.');await refresh();}
    else setNotice('لم تتأكد النتيجة. أعد المحاولة بالمعلومات نفسها أو حدّث الحالة.');
   }catch{if(current())setNotice('تعذر التحقق. احتفظ بالمعلومات وأعد المحاولة نفسها.');}
  }finally{if(current())setBusy(false);}
 }
 function submit(){
  if(!purchase||!reviewed||!evidence.trim())return;
  const text=evidence.trim();
  const input:ShoppingPurchaseOutcomeInput={revision:row.revision,commandId:purchase.commandId,outcome,
   ...(outcome==='confirmed'?{externalRef:text}:{diagnosticCode:text})};
  void send(input);
 }
 if(!['accepted','purchasing','purchase_unknown'].includes(row.state))return null;
 return <Space orientation="vertical" style={{width:'100%'}}>
  {notice?<Alert type="info" showIcon title={notice}/>:null}
  {!open?<Button disabled={disabled||busy} onClick={show}>
   {row.state==='accepted'?'تسجيل نية الشراء':'مراجعة محاولة الشراء'}</Button>:null}
  {open&&row.state==='accepted'?<>
   <Typography.Text>تسجيل النية يحفظ محاولة واحدة مرتبطة بالعرض المقبول. لا ينفذ شراءً أو دفعًا.</Typography.Text>
   <Button type="primary" disabled={disabled||busy} onClick={()=>void begin()}>
    {intent?'إعادة التحقق من النية نفسها':'حفظ نية الشراء'}</Button>
  </>:null}
  {open&&row.state!=='accepted'&&purchase?<>
   <Typography.Text>{'حالة المحاولة · '+({pending:'بانتظار النتيجة',unknown:'غير محسومة',confirmed:'مؤكدة',failed:'فاشلة'}[purchase.status])}</Typography.Text>
   {pending?<Button disabled={disabled||busy} onClick={()=>void send(pending)}>إعادة إرسال النتيجة نفسها</Button>:
    ['pending','unknown'].includes(purchase.status)?<Form layout="vertical" onFinish={submit} disabled={disabled||busy}>
     <Form.Item label="النتيجة الموثقة"><Select aria-label="النتيجة الموثقة" value={outcome} onChange={setOutcome} options={[
      {value:'unknown',label:'غير محسومة'},{value:'confirmed',label:'شراء مؤكد'},{value:'failed',label:'لم يتم الشراء'}]}/></Form.Item>
     <Form.Item label={outcome==='confirmed'?'مرجع الشراء الموثق':'رمز دليل النتيجة'}>
      <Input aria-label={outcome==='confirmed'?'مرجع الشراء الموثق':'رمز دليل النتيجة'} value={evidence} maxLength={outcome==='confirmed'?128:256} onChange={e=>setEvidence(e.target.value)}/></Form.Item>
     <Checkbox checked={reviewed} onChange={e=>setReviewed(e.target.checked)}>راجعت دليل النتيجة</Checkbox>
     <Button type="primary" htmlType="submit" disabled={!reviewed||!evidence.trim()}>تسجيل النتيجة</Button>
    </Form>:null}
  </>:null}
  {open&&row.state!=='accepted'&&!purchase?<Button disabled={busy} onClick={()=>void inspect()}>إعادة تحميل المحاولة</Button>:null}
  {open?<Button disabled={busy} onClick={()=>{setOpen(false);setPending(undefined);setReviewed(false);setEvidence('');setNotice('')}}>إغلاق</Button>:null}
 </Space>;
}
