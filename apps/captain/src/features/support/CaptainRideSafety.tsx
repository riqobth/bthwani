import {useEffect,useRef,useState} from 'react';
import {uuid} from 'expo';
import {isDefiniteWriteRejection,validOrderMessageBody,type ProductClient,type Session,type SupportCase,type SupportCasePage} from '@bthwani/api-client';
import {Badge,Banner,Body,Button,Card,Field,ItemTitle,Row,Stack} from '@bthwani/ui/components';
import {readSupportCheckpoint,saveSupportCheckpoint,clearSupportCheckpoint} from '@bthwani/ui/support-request-checkpoint';
import {CaptainSafetyLocation} from './CaptainSafetyLocation';
import {useProductDateTime} from '@bthwani/ui/date-time';

type Props={client:ProductClient;session:Session;rideId?:number;active:boolean;onClose:()=>void};

export function CaptainRideSafety({client,session,rideId,active,onClose}:Props){
 const scope=client.context(session);
 if(!scope)return <Banner tone="warning" role="alert">تعذّر التحقق من الحساب.</Banner>;
 return <SafetyWorkspace key={scope+':'+String(rideId??'all')} {...{client,session,rideId,active,onClose,scope}}/>;
}

function SafetyWorkspace({client,session,rideId,active,onClose,scope}:Props&{scope:string}){
 const date=useProductDateTime();
 const [person,setPerson]=useState<number>();
 const [selected,setSelected]=useState<number>();
 const [list,setList]=useState<SupportCase[]>();
 const [detail,setDetail]=useState<SupportCasePage>();
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [body,setBody]=useState('');
 const [reply,setReply]=useState('');
 const [notice,setNotice]=useState('');
 const [error,setError]=useState('');
 const [version,setVersion]=useState(0);
 const [busy,setBusy]=useState(false);
 const [locked,setLocked]=useState(false);
 const [ready,setReady]=useState(false);
 const [creating,setCreating]=useState(false);
 const sending=useRef(false);
 const mounted=useRef(true);
 useEffect(()=>{mounted.current=true;return ()=>{mounted.current=false}},[]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: version retries account verification.
 useEffect(()=>{
  let live=true;
  void client.me(session).then(p=>{if(live)setPerson(p.personId)}).catch(()=>{if(live)setError('تعذّر التحقق من حساب الكابتن. أعد المحاولة.')});
  return ()=>{live=false};
 },[client,session,version]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: version requests a fresh server read.
 useEffect(()=>{
  if(person===undefined)return;
  let live=true;
  setReady(false);setError('');setList(undefined);setDetail(undefined);
  async function load(){
   try{
    if(selected!==undefined){
     const checkpoint=readSupportCheckpoint('captain-reply',scope,person!,selected);
     if(checkpoint){
      const found=await client.captainRideReplyByRequest(session,selected,checkpoint);
      if(!live)return;
      if(found){
       clearSupportCheckpoint('captain-reply',scope,person!,selected,checkpoint);
       setLocked(false);setReply('');setNotice('عُثر على الرد المسجل.');
       if(before!==undefined){setBefore(undefined);setBack([]);return;}
      }else setNotice('لم نتأكد من نتيجة رد سابق. أعد إدخال الرد نفسه لإكمال المحاولة.');
     }
     const page=await client.captainRideSupportCase(session,selected,before);
     if(live)setDetail(page);
    }else if(rideId!==undefined){
     const checkpoint=readSupportCheckpoint('captain-safety',scope,person!,rideId);
     if(checkpoint){
      const found=await client.captainRideSupportCaseByRequest(session,rideId,checkpoint);
      if(!live)return;
      if(found){
       clearSupportCheckpoint('captain-safety',scope,person!,rideId,checkpoint);
       setLocked(false);setBody('');setBefore(undefined);setBack([]);setSelected(found.id);setNotice('عُثر على بلاغ السلامة المسجل.');return;
      }
      if(!active){
       clearSupportCheckpoint('captain-safety',scope,person!,rideId,checkpoint);
      setNotice('لم يُسجل البلاغ قبل انتهاء الرحلة.');
      }else setNotice('لم نتأكد من تسجيل البلاغ. أعد إدخال الوصف لإكمال الإرسال.');
     }
     const page=await client.captainRideSupportCases(session,rideId,before);
     if(live){setList(page.items);setHasMore(page.more);setCreating(active&&page.items.length===0);}

    }else{
     const page=await client.captainRideSupportCases(session,undefined,before);
     if(live)setList(page.items);
     if(live)setHasMore(page.more);
    }
    if(live)setReady(true);
   }catch{if(live)setError('تعذّر تحميل بلاغات السلامة. أعد المحاولة.');}
  }
  void load();
  return ()=>{live=false};
 },[client,session,scope,person,rideId,active,selected,before,version]);
 const [hasMore,setHasMore]=useState(false);
 function open(id:number|undefined){
  setLocked(false);setSelected(id);setBefore(undefined);setBack([]);setReply('');setNotice('');setCreating(false);setVersion(v=>v+1);
 }
 async function submit(isReply:boolean){
  const text=(isReply?reply:body).trim();
  if(!validOrderMessageBody(text)||person===undefined||sending.current||(!isReply&&rideId===undefined)||isReply&&selected===undefined)return;
  const kind=isReply?'captain-reply':'captain-safety';
  const target=isReply?selected!:rideId!;
  sending.current=true;setBusy(true);setLocked(true);setError('');setNotice('');
  try{
   const saved=readSupportCheckpoint(kind,scope,person,target);
   const id=saved??uuid.v4();
   if(!saved)saveSupportCheckpoint(kind,scope,person,target,id);
   if(isReply){
    await client.replyCaptainRideSupportCase(session,target,id,text);
    clearSupportCheckpoint(kind,scope,person,target,id);
    if(mounted.current){setLocked(false);setReply('');setNotice('تم إرسال الرد.');setBefore(undefined);setBack([]);setVersion(v=>v+1);}
   }else{
    const c=await client.createCaptainRideSupportCase(session,target,id,'مساعدة السلامة للرحلة #'+target,text);
    clearSupportCheckpoint(kind,scope,person,target,id);
    if(mounted.current){setLocked(false);setBody('');setBefore(undefined);setBack([]);setSelected(c.id);setNotice('تم تسجيل البلاغ لدى الدعم.');setVersion(v=>v+1);}
   }
  }catch(e){
   if(!mounted.current)return;
   if(isDefiniteWriteRejection(e)){
    setLocked(false);
    // A conflict can follow a successful write whose response was lost.
    const id=readSupportCheckpoint(kind,scope,person,target);
    if(!isReply&&id){
     try{
      const found=await client.captainRideSupportCaseByRequest(session,target,id);
      if(found){
       clearSupportCheckpoint(kind,scope,person,target,id);
       setLocked(false);setBefore(undefined);setBack([]);setSelected(found.id);setBody('');setNotice('عُثر على البلاغ المسجل.');setVersion(v=>v+1);return;
      }
     }catch{setLocked(true);setError('تعذّر التحقق من نتيجة الإرسال. أعد المحاولة.');return;}
    }
    if(isReply&&id){
     try{
      const found=await client.captainRideReplyByRequest(session,target,id);
      if(found){
       clearSupportCheckpoint(kind,scope,person,target,id);
       setReply('');setNotice('عُثر على الرد المسجل.');setBefore(undefined);setBack([]);setVersion(v=>v+1);return;
      }
     }catch{setLocked(true);setError('تعذّر التحقق من نتيجة الرد. أعد المحاولة.');return;}
    }
    if(id)clearSupportCheckpoint(kind,scope,person,target,id);

    setError(e.status===409?'تغيّرت الحالة. حدّث المحادثة قبل إعادة المحاولة.':'تعذّر الإرسال لهذا البلاغ.');
   }else setError('لم نتأكد من نتيجة الإرسال. أعد المحاولة بالبيانات نفسها.');
  }finally{sending.current=false;if(mounted.current)setBusy(false);}
 }
 return <Card gap="md">
  <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
   <ItemTitle>{rideId===undefined?'بلاغات السلامة':`سلامة الرحلة #${rideId}`}</ItemTitle>
   <Button compact variant="ghost" disabled={busy} onPress={onClose}>إغلاق</Button>
  </Row>
  <Body color="muted">يراجع فريق الدعم البلاغات. عند وجود خطر فوري تواصل مع خدمات الطوارئ المحلية عندما يكون ذلك آمنًا.</Body>
  {rideId!==undefined&&active?<CaptainSafetyLocation/>:null}
  {notice?<Banner tone="success" role="status">{notice}</Banner>:null}
  {error?<Banner tone="warning" role="alert">{error}<Button compact variant="secondary" onPress={()=>setVersion(v=>v+1)}>تحديث</Button></Banner>:null}
  {!ready&&!detail&&!list&&!error?<Body role="status">جارٍ تحميل البلاغات…</Body>:null}
  {selected!==undefined&&detail?<>
   <Row gap="sm" flexWrap="wrap"><Badge tone={detail.case.state==='open'?'warning':'success'}>{detail.case.state==='open'?'مفتوح':'محلول'}</Badge>
    <Body>{detail.case.subject}</Body></Row>
   {[...detail.items].reverse().map(m=><Stack key={m.id} gap="xs" padding="sm" borderWidth={1} borderColor="border" radius="control">
    <Body emphasis="strong">{m.role==='captain'?'الكابتن':'الدعم'}</Body>
    <Body>{m.body}</Body><Body size="caption" color="muted">{date(m.createdAt)}</Body>
   </Stack>)}
   {detail.more&&detail.items.length?<Button compact variant="secondary" onPress={()=>{setBack(v=>[...v,before]);setBefore(detail.items[detail.items.length-1]!.id)}}>رسائل أقدم</Button>:null}
   {back.length?<Button compact variant="secondary" onPress={()=>{setBefore(back[back.length-1]);setBack(v=>v.slice(0,-1))}}>الرسائل الأحدث</Button>:null}
   {detail.case.resolution?<Body>{detail.case.resolution}</Body>:null}
   {detail.case.state==='open'?<>
    <Field label="ردك على الدعم" hint="حتى 1000 حرف دون فواصل أسطر." multiline maxLength={1000} value={reply} disabled={busy||locked} onChangeText={setReply}/>
    <Button disabled={busy||!validOrderMessageBody(reply.trim())} onPress={()=>void submit(true)}>إرسال الرد</Button>
   </>:null}
   <Button compact variant="secondary" disabled={busy} onPress={()=>open(undefined)}>قائمة البلاغات</Button>
  </>:selected===undefined&&ready&&rideId!==undefined&&creating&&active?<>
   <Field label="صف مشكلة السلامة" hint="حتى 1000 حرف دون فواصل أسطر." multiline maxLength={1000} value={body} disabled={busy||locked} onChangeText={setBody}/>
   <Button disabled={busy||!validOrderMessageBody(body.trim())} onPress={()=>void submit(false)}>{busy?'جارٍ الإرسال…':'إرسال بلاغ السلامة'}</Button>
   {list?.length?<Button compact variant="secondary" disabled={busy} onPress={()=>setCreating(false)}>العودة للبلاغات</Button>:null}
  </>:selected===undefined&&list?<>
   {!list.length?<Body role="status">{active?'لا توجد بلاغات سلامة مسجلة.':'لا توجد بلاغات سلامة مسجلة لهذه الرحلة.'}</Body>:null}
   {list.map(c=><Button key={c.id} variant="secondary" onPress={()=>open(c.id)}>{`بلاغ #${c.id} · رحلة #${c.rideId} · ${c.state==='open'?'مفتوح':'محلول'}`}</Button>)}
   {hasMore&&list.length?<Button compact variant="secondary" onPress={()=>{setBack(v=>[...v,before]);setBefore(list[list.length-1]!.latestMessageId)}}>بلاغات أقدم</Button>:null}
   {back.length?<Button compact variant="secondary" onPress={()=>{setBefore(back[back.length-1]);setBack(v=>v.slice(0,-1))}}>البلاغات الأحدث</Button>:null}
   {rideId!==undefined&&active?<Button disabled={busy} onPress={()=>setCreating(true)}>بلاغ سلامة جديد</Button>:null}
  </>:null}
  <Button compact variant="secondary" disabled={busy} onPress={()=>setVersion(v=>v+1)}>تحديث</Button>
 </Card>;
}
