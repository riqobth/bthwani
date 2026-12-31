import {useEffect,useRef,useState} from 'react';
import {ServiceError,type productClient,type Session,type StoreOwnershipTransferProposal} from '@bthwani/api-client';
import {Banner,Body,Button,SectionTitle,Stack} from '@bthwani/ui/components';

export function StoreTransferInbox({client,session,disabled}:{client:ReturnType<typeof productClient>;session:Session;disabled:boolean}){
 const [proposal,setProposal]=useState<StoreOwnershipTransferProposal|null>(null);
 const [error,setError]=useState('');
 const [review,setReview]=useState(false);
 const [busy,setBusy]=useState(false);
 const [open,setOpen]=useState(false);
 const generation=useRef(0);
 useEffect(()=>()=>{generation.current++},[]);
 async function load(){
  const n=++generation.current;setBusy(true);setError('');setReview(false);
  try{const p=await client.merchantStoreOwnershipTransferProposal(session);if(n===generation.current)setProposal(p)}
  catch(e){if(n===generation.current){setProposal(null);if(!(e instanceof ServiceError&&e.status===404))setError('تعذر تحميل مقترح نقل الملكية.')}}
  finally{if(n===generation.current)setBusy(false)}
 }
 async function consent(){
  if(!proposal||busy)return;
  const n=++generation.current;setBusy(true);setError('');
  try{const p=await client.consentStoreOwnershipTransfer(session,proposal.requestId);
   if(n===generation.current){setProposal(p);setReview(false);setError('تم تسجيل الموافقة.');}}
  catch{if(n===generation.current)setError('تعذر تأكيد النتيجة. حدّث الحالة قبل إعادة المحاولة.')}
  finally{if(n===generation.current)setBusy(false)}
 }
 return <Stack gap="sm" width={open?'100%':undefined}>
  <Stack alignSelf="flex-start">
   <Button variant="ghost" expanded={open} disabled={disabled||busy} onPress={()=>{setOpen(!open);if(!open)void load()}}>{open?'إغلاق نقل الملكية':'مقترحات نقل الملكية'}</Button>
  </Stack>
  {open?<Stack gap="sm"><SectionTitle>مراجعة نقل ملكية المتجر</SectionTitle>
   {error?<Banner tone="warning">{error}</Banner>:null}
   {proposal?<><Body>{proposal.storeName+' · متجر #'+proposal.storeId+' · من #'+proposal.fromMerchantId+' إلى #'+proposal.toMerchantId}</Body>
    <Body>{'السبب: '+proposal.reason}</Body>
    <Body>{'مراجع التحقق: '+proposal.fromVerificationRef+' / '+proposal.toVerificationRef}</Body>
    <Body>{'مرجع مراجعة الالتزامات: '+proposal.obligationsReviewRef}</Body>
    <ObligationSummary snapshot={proposal.obligationsSnapshot}/>
    <Body>{'موافقة المالك الحالي: '+(proposal.fromConsentRef?'مسجلة':'بانتظار الموافقة')+' · المالك الجديد: '+(proposal.toConsentRef?'مسجلة':'بانتظار الموافقة')}</Body>
    {review?<><Banner tone="warning">تؤكد موافقتك على نقل ملكية المتجر الموضح. يتغير الوصول بعد اعتماد المشغل.</Banner>
     <Button variant="primary" disabled={busy} onPress={()=>void consent()}>تأكيد موافقتي</Button>
     <Button variant="ghost" onPress={()=>setReview(false)}>إلغاء</Button></>:
     <Button disabled={busy} onPress={()=>setReview(true)}>مراجعة الموافقة</Button>}
   </>:<Body>لا يوجد مقترح متاح حاليًا.</Body>}
   <Button variant="ghost" disabled={busy} onPress={()=>void load()}>تحديث الحالة</Button>
  </Stack>:null}
 </Stack>;
}

function ObligationSummary({snapshot}:{snapshot:string}){
 const data=JSON.parse(snapshot) as Record<string,Array<Record<string,unknown>>>;
 const labels:Record<string,string>={orders:'طلبات قائمة أو غير مسوّاة',merchantBalances:'أرصدة التاجر السابق بجميع متاجره',
  cashCustody:'عهد نقدية قائمة',unpaidInvoices:'فواتير غير مدفوعة'};
 const fields:Record<string,string>={orderId:'الطلب',beneficiaryMerchantId:'المستفيد',status:'الحالة',currency:'العملة',
  totalMinor:'الإجمالي بالوحدة الصغرى',revision:'الإصدار',kind:'نوع الرصيد',balanceMinor:'الرصيد بالوحدة الصغرى',
  amountMinor:'المبلغ بالوحدة الصغرى',invoiceId:'الفاتورة',state:'الحالة'};
 return <Stack gap="sm"><SectionTitle>الالتزامات وقت المراجعة</SectionTitle>
  {Object.entries(data).map(([name,rows])=><Stack key={name} gap="sm"><Body>{labels[name]??name} · {rows.length}</Body>
   {rows.map(row=><Body key={JSON.stringify(row)}>{Object.entries(row).map(([k,v])=>(fields[k]??k)+': '+String(v)).join(' · ')}</Body>)}
  </Stack>)}
 </Stack>;
}
