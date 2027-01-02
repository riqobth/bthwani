import { useEffect, useMemo, useRef, useState } from 'react';
import { Platform } from 'react-native';
import { formatMoney, ServiceError, validCatalogueOffer, type CatalogueImportCommand, type CatalogueImportCreate, type CatalogueImportJob, type CatalogItem, type CatalogueVariant, type ProductCategorySuggestion } from '@bthwani/api-client';
import { Banner, Body, Button, Card, Field, ItemTitle, Stack } from '@bthwani/ui/components';
import { nativeCommandEnvironment } from '../../../commands/command-slot';
import { nativeCommandStorage } from '../../../commands/command-storage';
import { merchantRequestId, supportsMerchantRequestId } from '../../../commands/request-id';
import { changesExistingOffer, canUpdateExistingOffer, suggestOfferMatches, matchOfferBarcodes, importFields, mapOfferRows, offerImportPreferences, workbookOfferTable, parseOfferCSV, remainingImportTable, editImportCell, type ImportField, type ImportMapping, type ImportTable } from './catalog-import';
import { readOfferFile } from './read-offer-file';
import { webImportPreferenceStorage } from './import-preferences-storage';
import type { GTINAccess } from '../identity/GTINLookup';

const labels:Record<ImportField,string>={title:'اسم المنتج',unit:'وحدة البيع',priceMinor:'السعر بالوحدة الصغرى',
 currency:'العملة',stockQty:'عدد وحدات البيع',available:'التوفر',gtin:'الباركود',
 packKind:'نوع قياس العبوة',baseAmount:'مقدار العبوة',rateMinor:'سعر الوحدة المرجعية'};
function createStore(access:GTINAccess){
 try{
  const scope=access.client.context(access.session);
  if(!scope)return null;
  const env=Platform.OS==='web'?'':nativeCommandEnvironment(process.env.EXPO_PUBLIC_API_URL??'',process.env.EXPO_PUBLIC_IDENTITY_URL??'');
  return offerImportPreferences(Platform.OS==='web'?webImportPreferenceStorage:nativeCommandStorage,scope,access.storeId,env);
 }catch{return null}
}
export function CatalogImportPanel({access,items,busy,onChanged,onEdit}:{access:GTINAccess;items:CatalogItem[];busy:boolean;
 onChanged:()=>Promise<void>;onEdit:(id:number)=>void}){
 const store=useMemo(()=>createStore(access),[access]);
 const [job,setJob]=useState<CatalogueImportJob|null>(null);
 const [completed,setCompleted]=useState<CatalogueImportJob|null>(null);
 const [loadingJob,setLoadingJob]=useState(true);
 const [jobUnavailable,setJobUnavailable]=useState(false);
 const draft=useRef<CatalogueImportCreate|null>(null);
 const [draftPending,setDraftPending]=useState(false);
 const [table,setTable]=useState<ImportTable|null>(null);
 const [workbook,setWorkbook]=useState<{data:string;sheets:string[]}|null>(null);
 const [mapping,setMapping]=useState<ImportMapping|null>(null);
 const [review,setReview]=useState(false);
 const [matches,setMatches]=useState<Record<number,CatalogueVariant>>({});
 const [suggestions,setSuggestions]=useState<Record<number,CatalogueVariant[]>>({});
 const [categorySuggestions,setCategorySuggestions]=useState<Record<number,ProductCategorySuggestion[]>>({});
 const [selected,setSelected]=useState<Record<number,boolean>>({});
 const [focus,setFocus]=useState<number|null>(null);
 const [query,setQuery]=useState('');
 const [results,setResults]=useState<CatalogueVariant[]>([]);
 const [term,setTerm]=useState('');
 const [working,setWorking]=useState(false);
 const [message,setMessage]=useState('');

 const [cancelConfirm,setCancelConfirm]=useState(false);
 const [mapField,setMapField]=useState<ImportField|null>(null);
 const [editingRow,setEditingRow]=useState<number|null>(null);
 const lock=useRef(false),alive=useRef(true),authorized=useRef(access.active);
 authorized.current=access.active;
 useEffect(()=>{alive.current=true;return()=>{alive.current=false}},[]);
 const rows=useMemo(()=>table&&mapping?mapOfferRows(table,mapping):[],[table,mapping]);
 const counts=new Map<number,number>();
 Object.values(matches).forEach(v=>{counts.set(v.variantId,(counts.get(v.variantId)??0)+1)});
 const existing=new Map(items.map(i=>[i.variantId,i] as const));
 const eligible=(i:number)=>{
  const row=rows[i],match=matches[i];
  if(!row||row.error||!match)return false;
  if(row.gtin&&match.gtin!==row.gtin)return false;
  if(counts.get(match.variantId)!==1)return false;
  const old=existing.get(match.variantId);
  return !old||canUpdateExistingOffer(row,old);
 };
 const chosen=rows.map((_,i)=>i).filter(i=>selected[i]&&eligible(i));
 const disabled=busy||working||!access.active||loadingJob||jobUnavailable;
 async function loadJob(){
  setLoadingJob(true);
  try{
   const current=await access.client.getStoreCatalogueImport(access.session,access.storeId);
   if(!alive.current)return;
   setJob(current?.closed?null:current);setCompleted(current?.closed?current:null);setJobUnavailable(false);

  }catch{if(alive.current){setJobUnavailable(true);setMessage('تعذر قراءة دفعة الاستيراد من المتجر.')}}
  finally{if(alive.current)setLoadingJob(false)}
 }
 // biome-ignore lint/correctness/useExhaustiveDependencies: The panel is keyed by account and Store.
 useEffect(()=>{if(access.active)void loadJob()},[access.active]);
 function beginWork(){if(lock.current||disabled)return false;lock.current=true;setWorking(true);setMessage('');return true}
 function endWork(){lock.current=false;if(alive.current)setWorking(false)}
 function applyTable(parsed:ImportTable){
  let saved:ImportMapping|null=null;try{saved=store?.mapping(parsed.headers)??null}catch{}
  setTable(parsed);setMapping(saved??parsed.mapping);setReview(false);setMatches({});setSuggestions({});setCategorySuggestions({});setSelected({});setFocus(null);setMapField(null);setEditingRow(null);
 }
 function editCell(i:number,field:ImportField,value:string){
  if(!table||!mapping)return;
  const next=editImportCell({...table,mapping},i,field,value);
  setTable({...next,mapping:table.mapping});setMapping(next.mapping);
  setSelected(old=>({...old,[i]:false}));
  if(field==='title'||field==='gtin'){
   setMatches(old=>{const copy={...old};delete copy[i];return copy});
   setSuggestions({});setCategorySuggestions({});
  }
 }
 async function recoverRemaining(){
  if(!completed?.closed||completed.next>=completed.commands.length||!beginWork())return;
  try{
   const commands=completed.commands.slice(completed.next);
   const variants:CatalogueVariant[]=[];
   for(let start=0;start<commands.length;start+=4){
    const batch=await Promise.all(commands.slice(start,start+4).map(async command=>{
     const page=await access.client.storeCatalogue(access.session,access.storeId,'#'+command.input.variantId);
     const variant=page.find(v=>v.variantId===command.input.variantId);
     if(!variant)throw Error('missing');
     return variant;
    }));
    variants.push(...batch);
   }
   await onChanged();
   if(!alive.current||!authorized.current)return;
   const recovered=remainingImportTable(completed,variants);
   setTable(recovered.table);setMapping(recovered.table.mapping);setMatches(recovered.matches);
   setSelected({});setSuggestions({});setCategorySuggestions({});setFocus(null);setEditingRow(null);setReview(true);
   setMessage('راجع الصفوف المتبقية فقط. تبقى إيصالات الدفعة السابقة محفوظة.');
  }catch{if(alive.current)setMessage('تعذر استعادة بعض المطابقات الحالية. بقيت الدفعة الأصلية محفوظة. أعد المحاولة.')}
  finally{endWork()}
 }
 async function pick(){
  if(!store||!beginWork())return;
  try{
   const file=await readOfferFile();if(file===null||!alive.current)return;
   if(file.kind==='csv'){const parsed=parseOfferCSV(file.text);setWorkbook(null);applyTable(parsed);return}
   const preview=await access.client.previewStoreCatalogueWorkbook(access.session,access.storeId,file.data);
   if(!alive.current)return;
   if(preview.sheet){const parsed=workbookOfferTable(preview.rows);setWorkbook(null);applyTable(parsed)}
   else{setWorkbook({data:file.data,sheets:preview.sheets});setTable(null);setMapping(null);setReview(false)}
  }catch(e){if(alive.current)setMessage(e instanceof ServiceError?'تعذر فتح المصنف. تحقق من حدود الملف والصلاحية.':e instanceof Error?e.message:'تعذر قراءة الملف.')}finally{endWork()}
 }
 async function chooseSheet(sheet:string){
  if(!workbook||!beginWork())return;
  try{
   const preview=await access.client.previewStoreCatalogueWorkbook(access.session,access.storeId,workbook.data,sheet);
   if(!alive.current)return;
   const parsed=workbookOfferTable(preview.rows);setWorkbook(null);applyTable(parsed);
  }catch{if(alive.current)setMessage('تعذر فتح الورقة. تحقق من عناوين الأعمدة وحدود الصفوف.')}finally{endWork()}
 }
 function prepare(){
  if(!table||!mapping||!store||disabled)return;
  setMessage('');
  try{store?.saveMapping(table.headers,mapping)}catch{setMessage('تعذر تذكر المطابقة على هذا الجهاز. يمكنك متابعة الاستيراد.');}
  setMatches({});setSuggestions({});setCategorySuggestions({});setSelected({});setFocus(null);setResults([]);setReview(true);
 }
 function match(i:number,v:CatalogueVariant){
  setMatches(old=>({...old,[i]:v}));setSelected(old=>({...old,[i]:!existing.has(v.variantId)}));setFocus(null);setResults([]);setMessage('');
 }
 async function autoMatch(){
  if(!beginWork())return;
  try{
   const result=await matchOfferBarcodes(rows,matches,
    code=>access.client.storeCatalogue(access.session,access.storeId,code),
    ()=>!alive.current||!authorized.current);
   if(alive.current&&authorized.current){
    setMatches(old=>({...old,...result.matches}));
    setSelected(old=>({...old,...Object.fromEntries(Object.entries(result.matches).map(([k,v])=>[k,!existing.has(v.variantId)]))}));
    setMessage(result.failed?'تعذرت مطابقة بعض الباركودات. أعد المحاولة أو ابحث يدويًا.':'اكتملت مطابقة الباركود. راجع الصفوف قبل الاعتماد.');
   }
  }catch{if(alive.current)setMessage('تعذرت المطابقة. أعد المحاولة.')}finally{endWork()}
 }
 async function suggestNames(){
  if(!beginWork())return;
  try{
   const result=await suggestOfferMatches(rows,matches,
    title=>access.client.storeCatalogue(access.session,access.storeId,title),
    ()=>!alive.current||!authorized.current);
   if(alive.current&&authorized.current){
    setSuggestions(result.suggestions);
    setMessage(result.failed?'تعذر جلب بعض الاقتراحات. أعد المحاولة أو ابحث يدويًا.':'راجع الاقتراحات واختر المطابقة المناسبة لكل صف.');
   }
  }finally{endWork()}
 }
 async function suggestCategories(){
  if(!beginWork())return;
  try{
   const indices=rows.map((r,i)=>!r.error&&r.title.length>0&&Array.from(r.title).length<=120?i:-1).filter(i=>i>=0);
   if(!indices.length)return;
   const titles=indices.flatMap(i=>{const row=rows[i];return row?[row.title]:[];});
   const result=await access.client.suggestStoreProductCategories(access.session,access.storeId,titles);
   if(alive.current&&authorized.current){
    setCategorySuggestions(Object.fromEntries(indices.map((i,n)=>[i,result[n]??[]])));
    setMessage('اقتراحات التصنيف للمراجعة فقط. يدير المشغّل تصنيف المنتج.');
   }
  }catch{if(alive.current)setMessage('تعذر جلب اقتراحات التصنيف. يمكنك متابعة الاستيراد.')}finally{endWork()}
 }
 async function search(after=0){
  if(!beginWork())return;
  try{
   const q=after?term:query.trim();
   const page=await access.client.storeCatalogue(access.session,access.storeId,q,after);
   if(alive.current){setResults(old=>after?[...old,...page]:page);setTerm(q)}
  }catch{if(alive.current)setMessage('تعذر البحث في الكتالوج.')}finally{endWork()}
 }
 async function stage(body:CatalogueImportCreate){
  if(!beginWork())return;
  try{
   const saved=await access.client.createStoreCatalogueImport(access.session,access.storeId,body);
   if(!alive.current)return;
   setJob(saved.closed?null:saved);setCompleted(saved.closed?saved:null);draft.current=null;setDraftPending(false);
   setMessage(saved.closed?'الدفعة السابقة مغلقة.':'تم حفظ الصفوف المعتمدة في المتجر. ابدأ التنفيذ عند الجاهزية.');
  }catch(e){
   if(alive.current){
    if(e instanceof ServiceError&&e.status===409){
     draft.current=null;setDraftPending(false);
     setMessage('توجد دفعة مفتوحة للمتجر. حدّث حالة الدفعة.');
     await loadJob();
    }else setMessage('لم تتأكد نتيجة حفظ الدفعة. أعد المحاولة بالمرجع نفسه أو حدّث الحالة.');
   }
  }finally{endWork()}
 }
 async function run(){
  if(!job||!beginWork())return;
  setCancelConfirm(false);
  let current=job;
  try{
   while(current.next<current.commands.length&&alive.current&&authorized.current){
    const next=await access.client.stepStoreCatalogueImport(access.session,access.storeId,current.requestId,current.next);
    if(!alive.current)return;
    if(next.next===current.next&&!next.rejection)throw Error('progress');
    current=next;setJob(current);
    if(current.rejection){setMessage('رُفض الصف الحالي. قد تكون النسخة تغيرت أو يتطلب المخزون جردًا. راجع العروض المؤكدة قبل إنهاء الدفعة.');return}
   }
   if(current.next===current.commands.length&&alive.current)setMessage('اكتملت معالجة العروض المعتمدة.');
  }catch{
   if(alive.current)setMessage('لم تتأكد نتيجة الصف الحالي. حدّث الحالة أو أعد الاستئناف بالمرجع نفسه.');
  }finally{endWork();if(alive.current){try{await onChanged()}catch{}}}
 }
 function approve(){
  if(disabled||!store||!chosen.length||!supportsMerchantRequestId()||lock.current||draft.current)return;
  try{
   const commands:CatalogueImportCommand[]=chosen.flatMap(i=>{
    const row=rows[i],v=matches[i];
    if(!row||!v)return [];
    const input={requestId:merchantRequestId(),variantId:v.variantId,unit:row.unit,priceMinor:row.priceMinor,
     currency:row.currency,stockQty:row.stockQty,available:row.available,...(row.measurement?{measurement:row.measurement}:{})};
    if(!validCatalogueOffer(input))throw Error('بيانات غير صالحة.');
    const old=existing.get(v.variantId);
    return {title:v.title+' · '+v.label,input,...(old?{update:{itemId:old.id,title:old.title,revision:old.revision}}:{})};
   });
   const body={requestId:merchantRequestId(),commands};
   draft.current=body;setDraftPending(true);void stage(body);
  }catch{setMessage('تعذر تجهيز الصفوف. لم يُرسل أي عرض.')}
 }
 async function finish(){
  if(!job||!beginWork())return;
  try{
   const closed=await access.client.stepStoreCatalogueImport(access.session,access.storeId,job.requestId,job.next,true);
   if(alive.current){
    setCompleted(closed);setJob(null);setTable(null);setMapping(null);setReview(false);setMatches({});setSuggestions({});setCategorySuggestions({});setSelected({});
    setCancelConfirm(false);setMessage('تم إغلاق الدفعة.');
   }
  }catch{
   if(alive.current)setMessage('لم يتأكد إغلاق الدفعة. أعد الإغلاق بالمرجع نفسه أو حدّث الحالة.');
  }finally{endWork()}
 }
 return <Card gap="sm">
  <ItemTitle>استيراد عروض CSV وExcel</ItemTitle>
  <Body color="muted">حتى 100 صف. حد CSV ‏64 KiB وExcel ‏1 MiB. يُرسل ملف Excel إلى خادم BTHWANI للمعاينة. احفظ الباركود كنص واستخدم قيمًا دون صيغ.</Body>
  <Body color="muted">للعبوات الثابتة الجديدة، أضف packKind ‏(mass أو volume أو length) وbaseAmount بوحدة غ/مل/مم وrateMinor لكل كغ/لتر/متر. يجب أن تطابق وحدة البيع وسعر العبوة وعددها القياس المحدد.</Body>
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  {!store?<Banner tone="warning">تعذر فتح سياق الاستعادة. تحقق من الحساب والمتجر قبل الاستيراد.</Banner>:null}
  <Button variant="secondary" disabled={busy||working||loadingJob||!access.active} onPress={()=>void loadJob()}>تحديث حالة الدفعة</Button>
  {jobUnavailable?<Banner tone="warning">تعذر قراءة حالة الدفعة. حدّث الحالة قبل المتابعة.</Banner>:null}
  {(()=>{const activeJob=job??completed;return activeJob?<Stack gap="xs">
   <Body emphasis="strong">إيصالات الصفوف المؤكدة</Body>
   {activeJob.receipts.map(receipt=><Body key={receipt.index}>
    {activeJob.commands[receipt.index]?.title} · عرض #{receipt.itemId} · إصدار {receipt.revision}
   </Body>)}
   {activeJob.receipts.length<activeJob.next?
    <Body color="muted">بعض الإيصالات القديمة لم تُسجل. راجع العروض في الكتالوج.</Body>:null}
  </Stack>:null;})()}
  {job?<Stack gap="sm">
   <Body role="status">تم تأكيد {job.next} من {job.commands.length} عرضًا.</Body>
   {job.next<job.commands.length?<Body>الصف التالي · {job.commands[job.next]?.title}</Body>:null}
   {job.rejection?<Banner tone="warning">رُفض الصف الحالي. قد تكون النسخة تغيرت أو يتطلب المخزون جردًا. راجع العروض المؤكدة قبل إنهاء الدفعة.</Banner>:null}
   {job.next<job.commands.length?<Button disabled={disabled} onPress={()=>void run()}>تنفيذ أو استئناف الدفعة</Button>:
    <Button disabled={disabled} onPress={()=>void finish()}>إغلاق الدفعة</Button>}
   {job.rejection?<Button variant="secondary" disabled={disabled} onPress={()=>setCancelConfirm(true)}>إنهاء بعد الرفض</Button>:null}
   {cancelConfirm?<Button variant="secondary" disabled={disabled} onPress={()=>void finish()}>تأكيد ترك الصفوف المتبقية</Button>:null}
  </Stack>:null}
  {!job&&completed?.closed&&completed.next<completed.commands.length&&!review?
   <Button variant="secondary" disabled={disabled} onPress={()=>void recoverRemaining()}>مراجعة الصفوف المتبقية وتصحيحها</Button>:null}
  {!job&&draftPending&&draft.current?<Button disabled={disabled} onPress={()=>{if(draft.current)void stage(draft.current)}}>إعادة حفظ الدفعة بالمرجع نفسه</Button>:null}
  {!job&&!draftPending&&store?<Stack gap="sm">
   <Button variant="secondary" disabled={disabled} onPress={()=>void pick()}>اختيار ملف CSV أو Excel</Button>
   {workbook?<Stack gap="sm"><Body>اختر ورقة للمعاينة.</Body>
    {workbook.sheets.map(name=><Button key={name} variant="secondary" disabled={disabled} onPress={()=>void chooseSheet(name)}>{name}</Button>)}
   </Stack>:null}
   {table&&mapping&&!review?<Stack gap="sm">
    <Body>طابق الأعمدة مع بيانات العرض.</Body>
    <Button variant="secondary" disabled={disabled} onPress={()=>{
     let cleared=true;try{store?.clearMapping()}catch{cleared=false}
     setMapping(table.mapping);setMapField(null);setMessage(cleared?'تمت استعادة المطابقة التلقائية.':'تعذر مسح المطابقة المحفوظة على الجهاز.');
    }}>استعادة المطابقة التلقائية</Button>
    {importFields.map(k=><Stack key={k} gap="xs">
     <Button variant="secondary" disabled={disabled} onPress={()=>setMapField(mapField===k?null:k)}>
      {labels[k]} · {mapping[k]>=0?table.headers[mapping[k]]:'غير محدد'}</Button>
     {mapField===k?<><Button compact variant="secondary" onPress={()=>{setMapping({...mapping,[k]:-1});setMapField(null)}}>بدون عمود</Button>
      {table.headers.map((h,i)=><Button key={h} compact variant="secondary" onPress={()=>{setMapping({...mapping,[k]:i});setMapField(null)}}>{h}</Button>)}</>:null}
    </Stack>)}
    <Button disabled={disabled||rows.some(r=>r.error==='راجع مطابقة الأعمدة.')} onPress={prepare}>مراجعة الصفوف</Button>
   </Stack>:null}
   {review?<Stack gap="sm">
    <Button variant="secondary" disabled={disabled} onPress={()=>setReview(false)}>تعديل مطابقة الأعمدة</Button>
    <Button variant="secondary" disabled={disabled} onPress={()=>void autoMatch()}>مطابقة الباركود تلقائيًا</Button>
    <Button variant="secondary" disabled={disabled||!rows.some((r,i)=>!r.error&&!r.gtin&&!matches[i])} onPress={()=>void suggestNames()}>اقتراح مطابقات بالأسماء</Button>
    <Button variant="secondary" disabled={disabled||!rows.some(r=>!r.error&&r.title.length>0&&Array.from(r.title).length<=120)} onPress={()=>void suggestCategories()}>اقتراح التصنيفات</Button>
    <Body role="status">جديد {rows.filter((_,i)=>{const m=matches[i];return !!m&&!existing.has(m.variantId);}).length} ·
     موجود {rows.filter((_,i)=>{const m=matches[i];return !!m&&existing.has(m.variantId);}).length} ·
     يحتاج مراجعة {rows.filter((r,i)=>{const m=matches[i];return !!r.error||!m||(counts.get(m.variantId)??0)>1;}).length}</Body>
    {rows.map((r,i)=>{
     const v=matches[i],old=v?existing.get(v.variantId):undefined;
     return <Stack key={r.line} gap="xs">
      <Body emphasis="strong">صف {r.line} · {r.title}</Body>
      <Body>{r.unit} · {formatMoney(r.priceMinor,r.currency)} ({r.priceMinor} وحدة صغرى) · المخزون {r.stockQty} · {r.available?'متاح':'متوقف'}</Body>
      {r.measurement?<Body color="muted">عبوة ثابتة · {r.measurement.baseAmount} {r.measurement.kind==='mass'?'غ':r.measurement.kind==='volume'?'مل':'مم'} · السعر المرجعي {formatMoney(r.measurement.rateMinor,r.currency)}</Body>:null}
      {categorySuggestions[i]?.length?<Body color="muted">تصنيفات مقترحة · {(categorySuggestions[i]??[]).map(c=>c.nameAr).join('، ')}</Body>:null}
      <Button compact variant="secondary" disabled={disabled} onPress={()=>setEditingRow(editingRow===i?null:i)}>
       {editingRow===i?'إنهاء تعديل الصف':'تصحيح بيانات الصف'}</Button>
      {editingRow===i&&table&&mapping?<Stack gap="xs">
       {importFields.map(field=><Field key={field} label={labels[field]} value={table.rows[i]?.[mapping[field]]??''}
        disabled={disabled||mapping[field]<0&&table.headers.length>=32}
        onChangeText={value=>editCell(i,field,value)}/>)}
      </Stack>:null}
      {r.error?<Banner tone="warning">{r.error}</Banner>:<>
       {!v&&suggestions[i]?.length?<Stack gap="xs">
        <Body color="muted">اقتراحات الكتالوج · اختر المطابقة بعد المراجعة</Body>
        {suggestions[i].map(option=><Button key={option.variantId} variant="secondary" disabled={disabled} onPress={()=>match(i,option)}>
         {option.title} · {option.brand} · {option.label} {option.gtin}</Button>)}
       </Stack>:null}
       {v?<><Body>المطابقة · {v.title} · {v.brand} · {v.label}</Body>
        <Button compact variant="secondary" disabled={disabled} onPress={()=>{setMatches(old=>{const next={...old};delete next[i];return next});setSelected(old=>({...old,[i]:false}))}}>إزالة المطابقة</Button></>:null}
       {old?<><Body>العرض الحالي · {old.unit} · {formatMoney(old.priceMinor,old.currency)} · المخزون {old.stockQty} · {old.available?'متاح':'متوقف'}</Body>
        {r.measurement||r.unit!==old.unit||r.stockQty!==old.stockQty?<Banner tone="warning">تُدار وحدة البيع والمخزون من مسارهما المعتمد. راجع العرض والمخزون قبل الاستيراد.</Banner>:null}
        <Body color="muted">{r.measurement||r.unit!==old.unit||r.stockQty!==old.stockQty
         ?'لا يمكن اعتماد هذا الصف قبل مراجعة المخزون ووحدة البيع.'
         :changesExistingOffer(r,old)?'راجع السعر والتوفر قبل اعتماد التحديث.':'لا توجد تغييرات على العرض.'}</Body>
        <Button variant="secondary" disabled={disabled} onPress={()=>onEdit(old.id)}>تحرير العرض الموجود</Button></>:null}
       {v&&(counts.get(v.variantId)??0)>1?<Banner tone="warning">المتغير مكرر في الملف.</Banner>:null}
       {eligible(i)?<Button variant={selected[i]?'tonal':'secondary'} selected={!!selected[i]} disabled={disabled}
        onPress={()=>setSelected(old=>({...old,[i]:!old[i]}))}>{old?(selected[i]?'التحديث محدد للاعتماد':'تحديد التحديث للاعتماد'):(selected[i]?'محدد للاعتماد':'تحديد للاعتماد')}</Button>:null}
       <Button compact variant="secondary" disabled={disabled} onPress={()=>{setFocus(i);setQuery(r.title);setResults([]);setTerm('')}}>بحث عن المطابقة</Button>
      </>}
      {focus===i?<Stack gap="sm">
       <Field label="اسم المنتج أو الباركود" value={query} onChangeText={setQuery} disabled={disabled}/>
       <Button disabled={disabled} onPress={()=>void search()}>بحث الكتالوج</Button>
       {results.map(v=><Button key={v.variantId} variant="secondary" disabled={disabled||!!r.gtin&&v.gtin!==r.gtin} onPress={()=>match(i,v)}>
        {v.title} · {v.brand} · {v.label} {v.gtin}</Button>)}
       {results.length>0&&results.length%50===0?<Button compact variant="secondary" disabled={disabled} onPress={()=>{const last=results.at(-1);if(last)void search(last.variantId);}}>المزيد</Button>:null}
       <Button compact variant="secondary" onPress={()=>setFocus(null)}>إغلاق البحث</Button>
      </Stack>:null}
     </Stack>;
    })}
    <Button disabled={disabled||!chosen.length} onPress={approve}>{chosen.some(i=>{const m=matches[i];return !!m&&existing.has(m.variantId);})?`اعتماد ${chosen.length} عرضًا بالأسعار والكميات المعروضة`:`اعتماد إنشاء ${chosen.length} عرضًا جديدًا بالأسعار والكميات المعروضة`}</Button>
   </Stack>:null}
  </Stack>:null}
 </Card>;
}
