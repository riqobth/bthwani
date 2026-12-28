import {useEffect,useState} from 'react';
import {ServiceError,storePageKinds,type StorePage,type StorePageKind,type Session,type productClient} from '@bthwani/api-client';
import {Banner,Body,Button,Card,Field,Row,SectionTitle,Stack} from '@bthwani/ui/components';
import {storePageLabels,StorePageContent} from '@bthwani/ui/store-page-content';
import {merchantRequestId,supportsMerchantRequestId} from '../../../commands/request-id';
import {storePageDraftStorage,type PageDraft} from './store-page-drafts';

type Client=ReturnType<typeof productClient>;
type Drafts=Partial<Record<StorePageKind,PageDraft>>;
type Pages=Partial<Record<StorePageKind,StorePage>>;
const initialDraft=(page?:StorePage):PageDraft=>({baseRevision:page?.revision??0,
 arabic:page?.status==='published'?page.arabic:'',english:page?.status==='published'?page.english:''});
const toPages=(rows:StorePage[]):Pages=>Object.fromEntries(rows.map(p=>[p.kind,p]));

export function StoreInfoPagesEditor({client,session,storeId,busy}:{client:Client;session:Session;storeId:number;busy:boolean}) {
 const scope=client.context(session);
 if(!scope)return <Body role="status" color="muted">اختر متجرًا مصرحًا به لتحرير الصفحات.</Body>;
 return <Editor key={`${scope}:${storeId}`} client={client} session={session} scope={scope} storeId={storeId} busy={busy}/>;
}

function Editor({client,session,scope,storeId,busy}:{client:Client;session:Session;scope:string;storeId:number;busy:boolean}) {
 const [kind,setKind]=useState<StorePageKind>('about');
 const [pages,setPages]=useState<Pages>({});
 const [drafts,setDrafts]=useState<Drafts>({});
 const [load,setLoad]=useState<'loading'|'ready'|'error'>('loading');
 const [retry,setRetry]=useState(0);
 const [working,setWorking]=useState(false);
 const [storageError,setStorageError]=useState(false);
 const [notice,setNotice]=useState('');
 const [preview,setPreview]=useState(false);
 const [withdraw,setWithdraw]=useState(false);
 const [history,setHistory]=useState<StorePage[]|null>(null);
 const [historyBusy,setHistoryBusy]=useState(false);
 const [historyError,setHistoryError]=useState(false);
 const [needsReload,setNeedsReload]=useState(false);
 // biome-ignore lint/correctness/useExhaustiveDependencies: retry explicitly repeats the authorized read.
 useEffect(()=>{
  let live=true;setLoad('loading');setNotice('');setStorageError(false);
  void client.ownedStorePages(session,storeId).then(rows=>{
   if(!live)return;
   const current=toPages(rows), next:Drafts={};
   let failed=false;
   for(const k of storePageKinds){
    try{next[k]=storePageDraftStorage(scope,storeId,k).read()??initialDraft(current[k]);}
    catch{failed=true;next[k]=initialDraft(current[k]);}
   }
   setPages(current);setDrafts(next);setStorageError(failed);setNeedsReload(false);setLoad('ready');
  },()=>{if(live)setLoad('error')});
  return ()=>{live=false};
 },[client,session,storeId,scope,retry]);

 const current=pages[kind], draft=drafts[kind];
 const conflict=!!draft&&!draft.pending&&draft.baseRevision!==(current?.revision??0);
 const locked=busy||working||needsReload||!!draft?.pending||conflict;
 function persist(k:StorePageKind,d:PageDraft):boolean {
  try{storePageDraftStorage(scope,storeId,k).write(d);setStorageError(false);
   setDrafts(prev=>({...prev,[k]:d}));return true;
  }catch{setDrafts(prev=>({...prev,[k]:d}));setStorageError(true);return false}
 }
 function edit(field:'arabic'|'english',value:string) {
  if(!draft||locked)return;
  persist(kind,{...draft,[field]:value});setNotice('');
 }
 function switchKind(k:StorePageKind) {
  if(working)return;
  setKind(k);setPreview(false);setWithdraw(false);setHistory(null);setHistoryError(false);setNotice('');
 }
 async function send(status:'published'|'withdrawn',existing?:PageDraft) {
  const d=existing??draft;
  if(!d||working||!supportsMerchantRequestId())return;
  const ar=d.arabic.trim(),en=d.english.trim();
  if(!d.pending&&(conflict||needsReload||(status==='published'&&!ar)||(status==='withdrawn'&&current?.status!=='published')))return;
  const command=d.pending??{expectedRevision:d.baseRevision,requestId:merchantRequestId(),status,
   arabic:status==='published'?ar:'',english:status==='published'?en:''};
  const pending={...d,pending:command};
  if(!persist(kind,pending)){setNotice('تعذر حفظ الطلب محليًا. لم يُرسل أي تغيير.');return}
  setWorking(true);setNotice('');setWithdraw(false);
  try{
   const receipt=await client.changeOwnedStorePage(session,storeId,kind,command);
   const next={baseRevision:receipt.revision,arabic:command.status==='published'?command.arabic:d.arabic,
    english:command.status==='published'?command.english:d.english};
   setPages(prev=>({...prev,[kind]:receipt}));
   const storage=storePageDraftStorage(scope,storeId,kind);
   try{
    // Save the resulting draft before removing only this request's recovery slot.
    const recovered=storage.finish(d,next,command.requestId)??next;
    setDrafts(prev=>({...prev,[kind]:recovered}));setStorageError(false);
   }catch{setNeedsReload(true);setStorageError(true);setNotice('تم التغيير، وتعذر تحديث المسودة المحلية. أعد التحميل.');return}
   setNotice(command.status==='published'?'نُشرت الصفحة.':'سُحبت الصفحة من العرض العام.');
   try{const rows=await client.ownedStorePages(session,storeId);setPages(toPages(rows));}
   catch{setNeedsReload(true);setNotice('تم التغيير. أعد التحميل للتحقق من النسخة الحالية.');}
  }catch(error){
   if(error instanceof ServiceError&&[400,409].includes(error.status)){
    try{
     const storage=storePageDraftStorage(scope,storeId,kind);
     const recovered=storage.finish(d,{baseRevision:d.baseRevision,arabic:d.arabic,english:d.english},command.requestId);
     setDrafts(prev=>({...prev,[kind]:recovered??initialDraft(current)}));
    }catch{setStorageError(true)}
    setNeedsReload(true);
    setNotice(error.status===409?'تغيرت الصفحة. أعد تحميل النسخة الحالية لمراجعة مسودتك.':'تعذر قبول النص. أعد تحميل الصفحة وراجع المسودة.');
   }else if(error instanceof ServiceError&&[401,403,404].includes(error.status)){
    setNotice('تعذر التحقق من الصلاحية. احتفظنا بالطلب السابق للتحقق منه بعد استعادة الوصول.');
   }else{
    setNotice('لم نتمكن من تأكيد النتيجة. أعد التحقق من الطلب نفسه بأمان.');
   }
  }finally{setWorking(false)}
 }
 async function readHistory(more=false) {
  if(historyBusy)return;
  setHistoryBusy(true);setHistoryError(false);
  try{
   const rows=await client.ownedStorePageHistory(session,storeId,kind,more?history?.at(-1)?.revision:undefined);
   setHistory(prev=>more?[...(prev??[]),...rows]:rows);
  }catch{setHistoryError(true)}
  finally{setHistoryBusy(false)}
 }
 function resolve(useLocal:boolean) {
  if(!draft)return;
  const next=useLocal?{...draft,baseRevision:current?.revision??0}:initialDraft(current);
  if(persist(kind,next))setNotice(useLocal?'احتُفظ بالمسودة لمراجعتها ونشرها.':'تم اعتماد النسخة الحالية.');
 }
 function reload() {setRetry(n=>n+1)}
 return <Card testID="merchant-store-pages-editor" gap="md">
  <SectionTitle>صفحات المتجر</SectionTitle>
  <Body color="muted">حرر الصفحات واحفظ مسوداتك على هذا الجهاز. تظهر النسخة المنشورة للعملاء بعد النشر.</Body>
  {load==='loading'?<Body role="status">جارٍ تحميل الصفحات…</Body>:load==='error'?<>
   <Banner tone="warning" role="alert">تعذر تحميل الصفحات أو التحقق من صلاحيتك.</Banner>
   <Button onPress={reload}>إعادة المحاولة</Button>
  </>:<>
   <Row gap="xs" flexWrap="wrap">{storePageKinds.map(k=><Button key={k} compact selected={kind===k}
    variant={kind===k?'tonal':'secondary'} disabled={working||historyBusy} onPress={()=>switchKind(k)}>{storePageLabels[k]}</Button>)}</Row>
   {current?<Body size="caption" color="muted">{current.status==='published'?'النسخة المنشورة':'آخر سحب'} · {new Date(current.effectiveAt).toLocaleString('ar')}</Body>:null}
   {storageError?<Banner tone="warning" role="alert">تعذر حفظ المسودة على الجهاز. حاول الحفظ مجددًا قبل النشر.</Banner>:null}
   {notice?<Banner tone="info" role="status">{notice}</Banner>:null}
   {needsReload?<Button disabled={working} onPress={reload}>تحميل النسخة الحالية</Button>:null}
   {conflict?<Stack gap="sm">
    <Banner tone="warning" role="alert">تغيرت الصفحة منذ حفظ مسودتك. راجع النسخة الحالية قبل الاختيار.</Banner>
    <Body emphasis="strong">النسخة الحالية</Body>
    {current?.status==='published'?<><Body>{current.arabic}</Body>{current.english?<Body>{current.english}</Body>:null}</>:<Body>لا توجد نسخة منشورة حاليًا.</Body>}
    <Body emphasis="strong">مسودتك المحلية</Body>
    <Body>{draft?.arabic||'النص العربي فارغ'}</Body>{draft?.english?<Body>{draft.english}</Body>:null}
    <Row gap="sm" flexWrap="wrap">
     <Button onPress={()=>resolve(true)}>الاحتفاظ بمسودتي</Button>
     <Button onPress={()=>resolve(false)}>استخدام النسخة الحالية</Button>
    </Row>
   </Stack>:null}
   {draft&&!conflict?<>
    {!draft.arabic.trim()?<Banner tone="warning" role="status">الصفحة فارغة. أضف نصًا عربيًا لنشرها.</Banner>:null}
    <Field label="النص العربي" multiline numberOfLines={6} maxLength={8000} value={draft.arabic}
     disabled={locked} onChangeText={v=>edit('arabic',v)}/>
    <Field label="النص الإنجليزي الاختياري" multiline numberOfLines={4} maxLength={8000} value={draft.english}
     disabled={locked} onChangeText={v=>edit('english',v)}/>
    {preview&&draft.arabic.trim()?<Stack gap="sm" padding="md" background="surface" radius="card" borderWidth={1} borderColor="border">
     <StorePageContent preview page={{kind,arabic:draft.arabic,english:draft.english,effectiveAt:''}}/>
    </Stack>:null}
    {draft.pending?<Button variant="primary" disabled={working||busy} onPress={()=>void send(draft.pending?.status??'published',draft)}>
     التحقق من الطلب السابق
    </Button>:<Row gap="sm" flexWrap="wrap">
     <Button variant="primary" disabled={locked||!draft.arabic.trim()||!supportsMerchantRequestId()} onPress={()=>void send('published')}>نشر الصفحة</Button>
     <Button disabled={locked||!draft.arabic.trim()} onPress={()=>setPreview(v=>!v)}>{preview?'إغلاق المعاينة':'معاينة'}</Button>
     {current?.status==='published'?<Button variant="danger" disabled={locked} onPress={()=>setWithdraw(true)}>سحب الصفحة</Button>:null}
    </Row>}
    {withdraw?<Banner tone="warning" role="alert">
     ستختفي الصفحة من العرض العام. تبقى النسخ السابقة محفوظة.
     <Row gap="sm"><Button variant="danger" disabled={working} onPress={()=>void send('withdrawn')}>تأكيد السحب</Button>
      <Button onPress={()=>setWithdraw(false)}>إلغاء</Button></Row>
    </Banner>:null}
   </>:null}
   {storageError&&draft?<Button onPress={()=>persist(kind,draft)}>إعادة حفظ المسودة</Button>:null}
   {current?<Button variant="ghost" disabled={historyBusy||working} onPress={()=>{if(history)setHistory(null);else void readHistory()}}>
    {history?'إغلاق سجل النسخ':'سجل النسخ'}
   </Button>:null}
   {history?.map(p=><Stack key={p.revision} gap="xs" padding="sm" borderWidth={1} borderColor="border" radius="control">
    <Body emphasis="strong">نسخة {p.revision} · {p.status==='published'?'منشورة':'مسحوبة'}</Body>
    <Body size="caption" color="muted">{new Date(p.effectiveAt).toLocaleString('ar')}</Body>
    {p.status==='published'?<><Body>{p.arabic}</Body>{p.english?<Body>{p.english}</Body>:null}
     <Button disabled={locked} onPress={()=>{if(draft)persist(kind,{baseRevision:current?.revision??0,arabic:p.arabic,english:p.english});setHistory(null);setNotice('استُعيد النص إلى المسودة.')}}>استعادة النص إلى المسودة</Button>
    </>:null}
   </Stack>)}
   {history&&history.length>0&&history.length%50===0?<Button disabled={historyBusy} onPress={()=>void readHistory(true)}>نسخ أقدم</Button>:null}
   {historyError?<Banner tone="warning" role="alert">تعذر تحميل سجل النسخ. <Button onPress={()=>void readHistory(!!history)}>إعادة المحاولة</Button></Banner>:null}
  </>}
 </Card>;
}
