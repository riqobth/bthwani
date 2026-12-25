import {uuid} from 'expo';
import {useCallback,useEffect,useRef,useState} from 'react';
import {ServiceError,validOrderDocument,type Session} from '@bthwani/api-client';
import {pickPdfDocument,sharePdfDocument} from '@bthwani/ui-expo/order-conversation';
import type {Client} from '@bthwani/ui-expo/delivery-board';
import {Badge,Banner,Button,EmptyState,ItemTitle,Row,SkeletonCard,Stack} from '@bthwani/ui-expo/components';
import {EnterpriseCreateForm} from './EnterpriseCreateForm';
import {EnterpriseRequestDetail} from './EnterpriseRequestDetail';
import {ServiceCorrespondence} from './ServiceCorrespondence';
import {
 clearEnterpriseCheckpoint,clearEnterpriseUpload,readEnterpriseCheckpoint,readEnterpriseUpload,
 saveEnterpriseCheckpoint,saveEnterpriseUpload,type UploadCheckpoint,
} from './enterprise-request-checkpoint';
import {
 assertEnterpriseFingerprint,createFingerprint,EnterpriseFingerprintMismatch,uploadFingerprint,
} from './enterprise-request-fingerprint';
import type {EnterpriseDraft,EnterprisePolicyPage,EnterpriseRequest} from './enterprise-types';
import {serviceQuoteAccepted,serviceRequestStatusText} from './enterprise-request-state';

type CreateIntent=EnterpriseDraft&{requestId:string};
type UploadIntent=Omit<UploadCheckpoint,'fingerprint'>;
type Pending={create?:CreateIntent;upload?:UploadCheckpoint&{base64:string}};
class UploadRejected extends Error {
 constructor(readonly status:number,readonly previous:boolean){super('Upload rejected')}
}
function uploadError(error:unknown):string {
 if(error instanceof EnterpriseFingerprintMismatch)return 'يختلف الملف عن محاولة الرفع الأصلية. اختر ملف PDF الأصلي.';
 if(error instanceof UploadRejected){
  if(error.previous)return 'رُفضت إعادة الرفع، وما زالت نتيجة المحاولة السابقة غير مؤكدة. راجع الطلب والمستند الحالي.';
  if(error.status===429)return 'تم تجاوز معدل رفع المستندات. حاول لاحقًا.';
  if(error.status===409)return 'تغيّر الطلب أو بلغ حد المستندات. حدّث التفاصيل وراجع المرفقات.';
  if(error.status===400)return 'لم يُقبل ملف PDF. راجع الملف وحجمه ثم حاول مجددًا.';
  return 'لم يعد الطلب متاحًا للرفع. أعد التحقق من صلاحية الوصول.';
 }
 return 'لم يتأكد رفع المستند. أعد المحاولة بالملف الأصلي.';
}
const memory=new WeakMap<Session,Map<string,Pending>>();
function pendingFor(session:Session,key:string):Pending {
 let map=memory.get(session);
 if(!map){map=new Map();memory.set(session,map)}
 let pending=map.get(key);
 if(!pending){pending={};map.set(key,pending)}
 return pending;
}
async function documentForSharing(blob:Blob):Promise<{base64:string}> {
 if(blob.size<12||blob.size>1048576)throw new Error('Invalid document size');
 const base64=await new Promise<string>((resolve,reject)=>{
  const reader=new FileReader();
  reader.onload=()=>typeof reader.result==='string'?resolve(reader.result.split(',')[1]??''):reject(new Error('Invalid document'));
  reader.onerror=()=>reject(new Error('Document read failed'));
  reader.readAsDataURL(blob);
 });
 const doc={base64};
 if(!validOrderDocument(doc))throw new Error('Invalid document');
 return doc;
}
export function CustomerEnterpriseRequests({client,session,scope,person}:{
 client:Client;session:Session;scope:string;person:number;
}){
 const pending=pendingFor(session,`${scope}:${person}`);
 const [policies,setPolicies]=useState<EnterprisePolicyPage|null>(null);
 const [page,setPage]=useState<{items:EnterpriseRequest[];more:boolean}|null>(null);
 const [detail,setDetail]=useState<EnterpriseRequest|null>(null);
 const [selected,setSelected]=useState<number>();
 const [before,setBefore]=useState<number>();
 const [previous,setPrevious]=useState<(number|undefined)[]>([]);
 const [creating,setCreating]=useState(false);
 const [recoveredDraft,setRecoveredDraft]=useState<EnterpriseDraft>();
 const [checkpoint,setCheckpoint]=useState<string>();
 const [upload,setUpload]=useState<UploadCheckpoint>();
 const [uploadReviewed,setUploadReviewed]=useState<number>();
 const [restoring,setRestoring]=useState(true);
 const [recoveryBlocked,setRecoveryBlocked]=useState(false);
 const [restoreAttempt,setRestoreAttempt]=useState(0);
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState('');
 const [readError,setReadError]=useState('');
 const [notice,setNotice]=useState('');
 const [version,setVersion]=useState(0);
 const alive=useRef(false), generation=useRef(0), writing=useRef(false);
 const current=useCallback((row:EnterpriseRequest)=>{
  if(row.customerPersonId!==person)throw new ServiceError(503);
  return row;
 },[person]);
 const verifyPerson=useCallback(async()=>{
  const profile=await client.me(session);
  if(profile.personId!==person)throw new ServiceError(401);
 },[client,session,person]);
 const clearCreate=useCallback((id:string)=>{
  clearEnterpriseCheckpoint(scope,person,id);
  if(pending.create?.requestId===id)delete pending.create;
 },[scope,person,pending]);
 const clearUpload=useCallback((id:string)=>{
  clearEnterpriseUpload(scope,person,id);
  if(pending.upload?.requestId===id)delete pending.upload;
 },[scope,person,pending]);

 // biome-ignore lint/correctness/useExhaustiveDependencies: A retry restarts the authorization and checkpoint read.
 useEffect(()=>{
  alive.current=true;
  setRestoring(true);setRecoveryBlocked(false);setError('');
  const epoch=++generation.current;
  const live=()=>alive.current&&epoch===generation.current;
  async function restore(){
   try{
    await verifyPerson();
    const saved=readEnterpriseCheckpoint(scope,person);
    const savedUpload=readEnterpriseUpload(scope,person);
    if(live())setUpload(savedUpload);
    if(!saved)return;
    const id=saved.requestId;
    if(live())setCheckpoint(id);
    try{
     const found=await client.getCustomerServiceRequestByRequestId(session,id);
     if(!live())return;
     if(found){
      const row=current(found);
      clearCreate(id);setCheckpoint(undefined);setSelected(row.id);setDetail(row);
      setNotice('تم استرداد الطلب المسجّل.');
     }else setCreating(true);
    }catch(e){
     if(!live())return;
     if(e instanceof ServiceError&&e.status===404)setCreating(true);
     else throw e;
    }
   }catch{
    if(live()){
     setRecoveryBlocked(true);
     setError('تعذّر التحقق من المحاولة المحفوظة. أعد التحقق قبل بدء طلب جديد.');
    }
   }finally{if(live())setRestoring(false)}
  }
  void restore();
  return ()=>{alive.current=false;generation.current++};
 },[client,session,scope,person,clearCreate,restoreAttempt,verifyPerson,current]);

 // biome-ignore lint/correctness/useExhaustiveDependencies: A version change requests an explicit refresh.
 useEffect(()=>{
  if(restoring||busy)return;
  let active=true;
  const epoch=++generation.current;
  const live=()=>active&&alive.current&&epoch===generation.current;
  async function load(){
   try{
    await verifyPerson();
    const [available,result]=await Promise.all([
     client.customerServicePolicies(session),
     selected===undefined?client.customerServiceRequests(session,before):
      client.customerServiceRequest(session,selected),
    ]);
    await verifyPerson();
    if(!live())return;
    if(selected===undefined){
     const p=result as {items:EnterpriseRequest[];more:boolean};
     p.items.forEach(current);setPage(p);setDetail(null);
    }else{
     const row=current(result as EnterpriseRequest);
     if(row.id!==selected)throw new ServiceError(503);
     setDetail(row);setPage(null);
    }
    setPolicies(available);setReadError('');
   }catch{
    if(live()){setPage(null);setDetail(null);setPolicies(null);setReadError('تعذّر تحميل طلبات الخدمة. أعد التحقق.')}
   }
  }
  void load();
  const timer=setInterval(()=>void load(),15000);
  return ()=>{active=false;generation.current++;clearInterval(timer)};
 },[client,session,selected,before,restoring,busy,version,verifyPerson,current]);

 function refresh(){setVersion(v=>v+1)}
 function open(id:number){
  generation.current++;setDetail(null);setPage(null);setError('');setNotice('');
  setSelected(id);setCreating(false);
 }
 function back(){
  generation.current++;setSelected(undefined);setCreating(false);setDetail(null);setPage(null);
  setRecoveredDraft(undefined);
  setBefore(undefined);setPrevious([]);setError('');setNotice('');refresh();
 }
 async function perform(write:()=>Promise<void>){
  if(writing.current)return;
  writing.current=true;generation.current++;setBusy(true);setError('');setNotice('');
  try{await write()}finally{
   writing.current=false;
   if(alive.current){setBusy(false);refresh()}
  }
 }
 async function create(draft:EnterpriseDraft){
  await perform(async()=>{
   let id=checkpoint;
   let hadCheckpoint=true;
   let intent:CreateIntent|undefined;
   try{
    await verifyPerson();
    const saved=readEnterpriseCheckpoint(scope,person);
    hadCheckpoint=!!saved;
    id??=saved?.requestId??uuid.v4();
    intent=pending.create??{...draft,requestId:id};
    const fingerprint=await createFingerprint(intent);
    if(saved){
     if(saved.requestId!==intent.requestId)throw new EnterpriseFingerprintMismatch();
     assertEnterpriseFingerprint(saved.fingerprint,fingerprint);
    }
    saveEnterpriseCheckpoint(scope,person,{requestId:intent.requestId,fingerprint});
    pending.create=intent;
    setCheckpoint(intent.requestId);
    const result=current(await client.createCustomerServiceRequest(session,intent));
    clearCreate(intent.requestId);
    if(!alive.current)return;
    setCheckpoint(undefined);setCreating(false);setRecoveredDraft(undefined);setSelected(result.id);setDetail(result);
    setNotice('سُجّل طلب الخدمة.');
   }catch(e){
    if(!alive.current)return;
    if(e instanceof ServiceError&&e.status===409&&id&&intent){
     // The server serializes each request ID before checking the policy.
     // Read it back before retiring the rejected attempt.
     try{
      const found=current(await client.getCustomerServiceRequestByRequestId(session,id));
      clearCreate(id);
      if(!alive.current)return;
      setCheckpoint(undefined);setCreating(false);setRecoveredDraft(undefined);
      setSelected(found.id);setDetail(found);setNotice('عُثر على طلب بهذا المعرّف. راجع حالته.');
     }catch(readError){
      if(readError instanceof ServiceError&&readError.status===404){
       clearCreate(id);
       if(!alive.current)return;
       setCheckpoint(undefined);setRecoveredDraft(intent);setCreating(true);
       setError('تغيّرت سياسة الخدمة أو لم تعد متاحة. اختر السياسة الحالية وراجع المسودة.');
       refresh();
      }else if(alive.current)setError('تعذّر التحقق من الطلب المتعارض. أعد محاولة الطلب نفسه.');
     }
    }else if(e instanceof EnterpriseFingerprintMismatch){
     setError('تختلف البيانات عن المحاولة الأصلية. أعد إدخال البيانات الأصلية قبل إعادة الإرسال.');
    }else if(e instanceof ServiceError&&[400,403].includes(e.status)&&!hadCheckpoint&&id){
     // A first definitive rejection has no unknown earlier submission.
     clearCreate(id);setCheckpoint(undefined);
     setError('لم يُقبل الطلب. راجع السياسة والبيانات.');
    }else setError('لم يتأكد تسجيل الطلب. أعد التحقق أو أعد محاولة الطلب نفسه.');
   }
  });
 }
 async function pick(kind:string){
  if(!detail||writing.current)return;
  await perform(async()=>{
   try{
    const doc=await pickPdfDocument();
    if(!doc||!alive.current)return;
    await verifyPerson();
    const previous=readEnterpriseUpload(scope,person);
    const intent=previous??{id:detail.id,revision:detail.revision,kind,requestId:uuid.v4()};
    if(intent.id!==detail.id||intent.kind!==kind)throw new Error('Upload pending');
    await sendUpload(intent,doc.base64);
   }catch(e){if(alive.current)setError(uploadError(e))}
  });
 }
 async function retryUpload(){
  if(!upload||writing.current)return;
  const saved=pending.upload;
  if(!saved||saved.requestId!==upload.requestId){
   await perform(async()=>{
    try{
     const doc=await pickPdfDocument();
     if(!doc||!alive.current)return;
     await sendUpload(upload,doc.base64);
    }catch(e){if(alive.current)setError(uploadError(e))}
   });
  }else await perform(async()=>{
   try{await sendUpload(upload,saved.base64)}
   catch(e){if(alive.current)setError(uploadError(e))}
  });
 }
 async function sendUpload(intent:UploadIntent,base64:string){
  await verifyPerson();
  const fingerprint=await uploadFingerprint({...intent,base64});
  const previous=readEnterpriseUpload(scope,person);
  if(previous){
   if(previous.requestId!==intent.requestId||previous.id!==intent.id||
    previous.revision!==intent.revision||previous.kind!==intent.kind)throw new EnterpriseFingerprintMismatch();
   assertEnterpriseFingerprint(previous.fingerprint,fingerprint);
  }
  const checkpoint={requestId:intent.requestId,id:intent.id,revision:intent.revision,kind:intent.kind,fingerprint};
  saveEnterpriseUpload(scope,person,checkpoint);
  pending.upload={...checkpoint,base64};setUpload(checkpoint);
  let result:EnterpriseRequest;
  try{
   result=current(await client.uploadCustomerServiceDocument(session,intent.id,{
    revision:intent.revision,requestId:intent.requestId,kind:intent.kind,base64,
   }));
  }catch(e){
   if(e instanceof ServiceError&&[400,403,404,409,429].includes(e.status)){
    // A first definitive rejection can be retired. A prior unknown
    // submission remains recoverable even if this retry was rejected.
    if(!previous){clearUpload(intent.requestId);setUpload(undefined)}
    throw new UploadRejected(e.status,!!previous);
   }
   throw e;
  }
  clearUpload(intent.requestId);
  if(!alive.current)return;
  setUpload(undefined);setDetail(result);setSelected(result.id);setCreating(false);setNotice('سُجّل المستند.');
 }
 async function reviewUpload(close=false){
  if(!upload)return;
  await perform(async()=>{
   try{
    await verifyPerson();
    const row=current(await client.customerServiceRequest(session,upload.id));
    await verifyPerson();
    if(!alive.current)return;
    if(close&&uploadReviewed===row.revision){
     clearUpload(upload.requestId);setUpload(undefined);setUploadReviewed(undefined);
     setNotice('أُغلقت محاولة الرفع المحلية بعد مراجعة حالة الطلب.');
    }else{
     setUploadReviewed(row.revision);
     if(close)setError('تغيّر الطلب. راجع المستندات والحالة المحدّثة أولًا.');
    }
    setSelected(row.id);setDetail(row);setCreating(false);
   }catch{if(alive.current){setDetail(null);setError('تعذّر التحقق من الطلب. لم تُغلق محاولة الرفع.')}}
  });
 }
 async function readDocument(id:number){
  if(!detail)return;
  await perform(async()=>{
   try{
    await verifyPerson();
    const blob=await client.readCustomerServiceDocument(session,detail.id,id);
    const doc=await documentForSharing(blob);
    const profile=await client.me(session);
    if(alive.current&&profile.personId===person)await sharePdfDocument(doc,'bthwani-service.pdf');
   }catch{if(alive.current)setError('تعذّر فتح المستند. أعد التحقق من صلاحية الوصول.')}
  });
 }
 async function transition(kind:'accept'|'cancel',revision:number){
  if(!detail)return;
  const id=detail.id;
  await perform(async()=>{
   try{
    await verifyPerson();
    const result=current(await (kind==='accept'?
     client.acceptCustomerServiceQuote(session,id,{revision}):client.cancelCustomerServiceRequest(session,id,{revision})));
    if(!alive.current)return;
    if(result.id!==id||(kind==='accept'?!serviceQuoteAccepted(result,revision):result.status!=='cancelled'))
     throw new ServiceError(503);
    setDetail(result);setNotice(kind==='accept'?'تم قبول العرض.':'أُلغي الطلب.');
   }catch{
    try{
     const result=current(await client.customerServiceRequest(session,id));
     if(!alive.current)return;
     setDetail(result);
     if(kind==='accept'&&serviceQuoteAccepted(result,revision)||kind==='cancel'&&result.status==='cancelled')
      setNotice(kind==='accept'?'تم قبول العرض.':'أُلغي الطلب.');
     else setError('تغيّر الطلب أو لم تتأكد العملية. راجع الحالة والشروط قبل المحاولة.');
    }catch{if(alive.current){setDetail(null);setError('لم تتأكد العملية. أعد قراءة الطلب للتحقق.')}}
   }
  });
 }

 if(restoring)return <SkeletonCard/>;
 const unresolvedCreate=pending.create;
 const last=page?.items.at(-1);
 return <Stack gap="md" testID="customer-enterprise">
  {error||readError?<Stack gap="xs"><Banner tone="warning">{error||readError}</Banner>
   <Button variant="secondary" disabled={busy} onPress={()=>{if(recoveryBlocked)setRestoreAttempt(v=>v+1);else refresh()}}>إعادة التحقق</Button></Stack>:null}
  {notice?<Banner tone="success">{notice}</Banner>:null}
  {upload?<Stack gap="xs"><Banner tone="warning">توجد محاولة رفع غير مؤكدة. أعد إرسال ملف PDF الأصلي بالمعرّف نفسه.</Banner>
   <Row gap="xs" flexWrap="wrap">
    <Button disabled={busy} onPress={()=>void retryUpload()}>إعادة محاولة رفع المستند</Button>
    <Button disabled={busy} onPress={()=>void reviewUpload()}>مراجعة الطلب والمستند الحالي</Button>
   </Row>
   {detail&&detail.id===upload.id&&uploadReviewed===detail.revision?<>
    <Banner tone="warning">راجع المستند الحالي أولًا. قد تكون محاولة الرفع السابقة قد اكتملت بالفعل.</Banner>
    <Button variant="danger" disabled={busy} onPress={()=>void reviewUpload(true)}>إغلاق محاولة الرفع بعد المراجعة</Button>
   </>:null}
  </Stack>:null}
  {unresolvedCreate&&checkpoint?<Stack gap="xs">
   <Banner tone="warning">لم يتأكد تسجيل الطلب. أعد إرسال البيانات الأصلية بالمعرّف نفسه.</Banner>
   <Button disabled={busy||recoveryBlocked} onPress={()=>void create(unresolvedCreate)}>إعادة محاولة الطلب نفسه</Button>
  </Stack>:creating&&policies?<EnterpriseCreateForm key={checkpoint??'new'} client={client} session={session}
   policies={policies} initialDraft={recoveredDraft} busy={busy} recovering={!!checkpoint}
   onSubmit={draft=>void create(draft)} onBack={back}/>:
   selected!==undefined?detail?<><EnterpriseRequestDetail key={detail.id} row={detail} busy={busy} blocked={!!upload}
    onUpload={kind=>void pick(kind)} onRead={id=>void readDocument(id)}
    onAccept={rev=>void transition('accept',rev)} onCancel={rev=>void transition('cancel',rev)} onBack={back}/>
    <ServiceCorrespondence client={client} session={session} scope={scope} person={person} id={detail.id} status={detail.status}
     onChanged={()=>{setNotice('تعذّر إرسال الرسالة. راجع حالة الطلب المحدّثة.');refresh()}}/></>:
    !error&&!readError?<SkeletonCard/>:null:
   <>
    <Row gap="sm" flexWrap="wrap" alignItems="center">
     <ItemTitle>طلبات الخدمة</ItemTitle>
     <Button variant="primary" disabled={busy||recoveryBlocked||!!checkpoint||!!upload||!policies?.items.length} onPress={()=>setCreating(true)}>طلب خدمة جديدة</Button>
    </Row>
    {page?page.items.length?page.items.map(row=><Row key={row.id} gap="sm" flexWrap="wrap" alignItems="center">
     <Button flex={1} variant="secondary" disabled={busy} onPress={()=>open(row.id)}>{`#${row.id} · ${row.policy.name}`}</Button>
      <Badge tone={row.status==='accepted'||row.status==='completed'?'success':
       row.status==='in_progress'?'accent':'neutral'}>{serviceRequestStatusText[row.status]}</Badge>
    </Row>):<EmptyState title="لا توجد طلبات خدمة بعد." description="اختر خدمة متاحة لإنشاء طلب جديد."/>:!error&&!readError?<SkeletonCard/>:null}
    {page?<Row gap="xs" flexWrap="wrap">
     {previous.length?<Button disabled={busy} onPress={()=>{setBefore(previous.at(-1));setPrevious(p=>p.slice(0,-1));setPage(null)}}>الصفحة السابقة</Button>:null}
     {page.more&&last?<Button disabled={busy} onPress={()=>{setPrevious(p=>[...p,before]);setBefore(last.id);setPage(null)}}>الصفحة التالية</Button>:null}
    </Row>:null}
   </>}
 </Stack>;
}
