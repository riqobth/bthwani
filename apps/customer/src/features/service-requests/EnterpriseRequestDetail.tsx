import {useEffect,useState} from 'react';
import {formatMoney} from '@bthwani/api-client';
import {useProductDateTime} from '@bthwani/ui-expo/date-time';
import {Badge,Banner,Body,Button,ItemTitle,Row,Stack} from '@bthwani/ui-expo/components';
import {serviceQuoteExpired,serviceRequestStatusText} from './enterprise-request-state';
import type {EnterpriseRequest} from './enterprise-types';

type Review={kind:'quote'|'cancel';id:number;revision:number};
type UploadReview={kind:string;id:number;revision:number};

export function EnterpriseRequestDetail({row,busy,blocked,onUpload,onRead,onAccept,onCancel,onBack}:{
 row:EnterpriseRequest;busy:boolean;blocked:boolean;onUpload:(kind:string)=>void;onRead:(id:number)=>void;
 onAccept:(revision:number)=>void;onCancel:(revision:number)=>void;onBack:()=>void;
}){
 const date=useProductDateTime();
 const [review,setReview]=useState<Review|null>(null);
 const [uploadReview,setUploadReview]=useState<UploadReview|null>(null);
 const [now,setNow]=useState(Date.now);
 useEffect(()=>{
  if(!row.quote||row.status!=='quoted')return;
  const delay=Date.parse(row.quote.expiresAt)-now;
  if(!Number.isFinite(delay)||delay<=0)return;
  const timer=setTimeout(()=>setNow(Date.now()),Math.min(delay+1,2147483647));
  return ()=>clearTimeout(timer);
 },[row.quote,row.status,now]);
 const expired=row.quote?serviceQuoteExpired(row.quote.expiresAt,now):true;
 const canChange=row.status==='requested'||row.status==='quoted';
 const activeReview=review?.id===row.id&&review.revision===row.revision?review:null;
 const activeUpload=uploadReview?.id===row.id&&uploadReview.revision===row.revision?uploadReview:null;
 const canAccept=row.status==='quoted'&&!!row.quote&&row.quote.revision===row.revision&&
  !serviceQuoteExpired(row.quote.expiresAt,Date.now());
 function openReview(kind:Review['kind']){
  if(busy||blocked||(kind==='quote'?!canAccept:!canChange))return;
  setReview({kind,id:row.id,revision:row.revision});
 }
 function confirmReview(kind:Review['kind']){
  if(busy||blocked||!activeReview||activeReview.kind!==kind||
   (kind==='quote'?!canAccept||!row.quote||serviceQuoteExpired(row.quote.expiresAt,Date.now()):!canChange))return;
  const revision=activeReview.revision;
  setReview(null);
  if(kind==='quote')onAccept(revision);else onCancel(revision);
 }
 return <Stack gap="md">
  <Button compact variant="ghost" disabled={busy} onPress={onBack}>العودة إلى الطلبات</Button>
  <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
   <ItemTitle>{`طلب الخدمة #${row.id}`}</ItemTitle>
   <Badge tone={row.status==='accepted'||row.status==='completed'?'success':
    row.status==='quoted'||row.status==='in_progress'?'accent':'neutral'}>{serviceRequestStatusText[row.status]}</Badge>
  </Row>
  <Body emphasis="strong">{row.policy.name}</Body>
  <Body>{row.description}</Body>
  <Body color="muted">{`تاريخ الطلب · ${date(row.createdAt)}`}</Body>
  {row.pickupAddress&&row.dropoffAddress?<Stack gap="xs">
   <Body>{`الاستلام · ${row.pickupAddress}`}</Body><Body>{`التسليم · ${row.dropoffAddress}`}</Body>
  </Stack>:null}
  <Stack gap="sm">
   <Body emphasis="strong">المستندات الخاصة</Body>
   {!row.policy.requiredDocumentKinds.length?<Body color="muted">لا توجد مستندات مطلوبة.</Body>:null}
   {row.policy.requiredDocumentKinds.map(kind=>{
    const doc=row.documents.find(d=>d.kind===kind);
    return <Stack key={kind} gap="xs">
     <Body>{kind+(doc?' · مرفق':' · مطلوب')}</Body>
     <Row gap="xs" flexWrap="wrap">
      {doc?<Button compact variant="secondary" disabled={busy} onPress={()=>onRead(doc.id)}>فتح المستند</Button>:null}
      {canChange?<Button compact variant="secondary" disabled={busy||blocked} onPress={()=>{
       if(row.status==='quoted')setUploadReview({kind,id:row.id,revision:row.revision});else onUpload(kind);
      }}>
       {doc?'استبدال المستند PDF':'إرفاق مستند PDF'}
      </Button>:null}
     </Row>
     {activeUpload?.kind===kind?<Stack gap="xs">
      <Banner tone="warning">رفع المستند يلغي العرض الحالي. هل تريد المتابعة؟</Banner>
      <Row gap="xs" flexWrap="wrap">
       <Button disabled={busy||blocked} onPress={()=>{
        if(!activeUpload||row.status!=='quoted'||busy||blocked)return;
        setUploadReview(null);onUpload(activeUpload.kind);
       }}>اختيار المستند والمتابعة</Button>
       <Button variant="ghost" onPress={()=>setUploadReview(null)}>رجوع</Button>
      </Row>
     </Stack>:null}
    </Stack>;
   })}
   {row.status==='quoted'&&canChange?<Body color="muted">استبدال مستند يلغي العرض الحالي حتى يصدر عرض جديد.</Body>:null}
  </Stack>
  {row.quote?<Stack background="surface" borderWidth={1} borderColor="border" radius="card" padding="md" gap="sm">
   <Body emphasis="strong">عرض السعر</Body>
   <Body>{formatMoney(row.quote.amountMinor,row.quote.currency)}</Body>
   <Body>{row.quote.scope}</Body>
   <Body color="muted">{`ينتهي في · ${date(row.quote.expiresAt)}`}</Body>
   <Body>{`شروط العرض · ${row.policy.quoteTerms}`}</Body>
   <Body>{`شروط الإلغاء · ${row.policy.cancellationTerms}`}</Body>
   {row.status==='quoted'&&expired?<Banner tone="warning">انتهت صلاحية العرض. انتظر عرضًا محدّثًا.</Banner>:null}
   {row.status==='quoted'&&!expired&&canAccept?(activeReview?.kind==='quote'?<>
    <Banner tone="info">راجع المبلغ والنطاق والشروط قبل قبول هذا الإصدار.</Banner>
    <Row gap="xs" flexWrap="wrap">
     <Button variant="primary" disabled={busy||blocked} onPress={()=>confirmReview('quote')}>تأكيد قبول العرض</Button>
     <Button variant="ghost" disabled={busy} onPress={()=>setReview(null)}>رجوع</Button>
    </Row>
   </>:<Button variant="primary" disabled={busy||blocked} onPress={()=>openReview('quote')}>مراجعة قبول العرض</Button>):null}
  </Stack>:null}
  {row.status==='accepted'||row.status==='in_progress'||row.status==='completed'?<Stack
   background="surface" borderWidth={1} borderColor="border" radius="card" padding="md" gap="sm">
   <Body emphasis="strong">تقدم الخدمة</Body>
   {row.status==='accepted'?<Banner tone="success">قُبل العرض، ولم يُسجّل بدء التنفيذ بعد. لا يعني القبول دفع أي مبلغ.</Banner>:null}
   {row.executionStartedAt?<Body>{`بدء التنفيذ · ${date(row.executionStartedAt)}`}</Body>:null}
   {row.executionCompletedAt?<Body>{`اكتمال التنفيذ · ${date(row.executionCompletedAt)}`}</Body>:null}
  </Stack>:null}
  {review&&!activeReview?<Banner tone="warning">تغيّر الطلب. راجع الإصدار الحالي قبل التأكيد.</Banner>:null}
  {canChange?(activeReview?.kind==='cancel'?<Stack gap="xs">
   <Banner tone="warning">{`تأكيد إلغاء الطلب؟ ${row.policy.cancellationTerms}`}</Banner>
   <Row gap="xs" flexWrap="wrap">
    <Button variant="danger" disabled={busy||blocked} onPress={()=>confirmReview('cancel')}>تأكيد إلغاء الطلب</Button>
    <Button variant="ghost" disabled={busy} onPress={()=>setReview(null)}>الاحتفاظ بالطلب</Button>
   </Row>
  </Stack>:<Button variant="danger" disabled={busy||blocked} onPress={()=>openReview('cancel')}>إلغاء الطلب</Button>):null}
 </Stack>;
}
