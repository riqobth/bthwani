import {useEffect,useMemo,useRef,useState} from 'react';
import {Platform} from 'react-native';
import {formatMoney,ServiceError,validSharedCatalogueOffer,type CatalogItem,type SharedCatalogueVariant} from '@bthwani/api-client';
import {Banner,Body,Button,Card,Field,ItemTitle,Row,Stack} from '@bthwani/ui-expo/components';
import {nativeStockTransferEnvironment} from '../inventory/stock-transfer-slot';
import {nativeStockTransferStorage,webStockTransferStorage} from '../inventory/stock-transfer-storage';
import {merchantRequestId,supportsMerchantRequestId} from '../request-id';
import {executeOfferImport,importFields,mapOfferRows,offerImportStore,parseOfferCSV,type ImportCommand,type ImportField,type ImportMapping,type ImportTable} from './catalog-import';
import {readOfferFile} from './read-offer-file';
import type {GTINAccess} from './GTINLookup';

const labels:Record<ImportField,string>={title:'اسم المنتج',unit:'وحدة البيع',priceMinor:'السعر بالوحدة الصغرى',
 currency:'العملة',stockQty:'المخزون الأولي',available:'التوفر',gtin:'الباركود'};
function createStore(access:GTINAccess){
 try{
  const scope=access.client.context(access.session);
  if(!scope)return null;
  const env=Platform.OS==='web'?'':nativeStockTransferEnvironment(process.env.EXPO_PUBLIC_API_URL??'',process.env.EXPO_PUBLIC_IDENTITY_URL??'');
  return offerImportStore(Platform.OS==='web'?webStockTransferStorage:nativeStockTransferStorage,scope,access.storeId,env);
 }catch{return null}
}
export function CatalogImportPanel({access,items,busy,onChanged,onEdit}:{access:GTINAccess;items:CatalogItem[];busy:boolean;
 onChanged:()=>Promise<void>;onEdit:(id:number)=>void}){
 const store=useMemo(()=>createStore(access),[access]);
 const [progress,setProgress]=useState(()=>{try{return store?.progress()??null}catch{return 'unavailable' as const}});
 const [table,setTable]=useState<ImportTable|null>(null);
 const [mapping,setMapping]=useState<ImportMapping|null>(null);
 const [review,setReview]=useState(false);
 const [matches,setMatches]=useState<Record<number,SharedCatalogueVariant>>({});
 const [selected,setSelected]=useState<Record<number,boolean>>({});
 const [focus,setFocus]=useState<number|null>(null);
 const [query,setQuery]=useState('');
 const [results,setResults]=useState<SharedCatalogueVariant[]>([]);
 const [term,setTerm]=useState('');
 const [working,setWorking]=useState(false);
 const [message,setMessage]=useState('');
 const [rejected,setRejected]=useState(false);
 const [cancelConfirm,setCancelConfirm]=useState(false);
 const [mapField,setMapField]=useState<ImportField|null>(null);
 const lock=useRef(false),alive=useRef(true),authorized=useRef(access.active);
 authorized.current=access.active;
 useEffect(()=>{alive.current=true;return()=>{alive.current=false}},[]);
 const rows=useMemo(()=>table&&mapping?mapOfferRows(table,mapping):[],[table,mapping]);
 const counts=new Map<number,number>();
 Object.values(matches).forEach(v=>{counts.set(v.variantId,(counts.get(v.variantId)??0)+1)});
 const existing=new Map(items.filter(i=>i.sharedVariantId).map(i=>[i.sharedVariantId!,i]));
 const eligible=(i:number)=>!!rows[i]&&!rows[i]!.error&&!!matches[i]&&(!rows[i]!.gtin||matches[i]!.gtin===rows[i]!.gtin)&&counts.get(matches[i]!.variantId)===1&&!existing.has(matches[i]!.variantId);
 const chosen=rows.map((_,i)=>i).filter(i=>selected[i]&&eligible(i));
 const disabled=busy||working||!access.active||!store||progress==='unavailable';
 function beginWork(){if(lock.current||disabled)return false;lock.current=true;setWorking(true);setMessage('');return true}
 function endWork(){lock.current=false;if(alive.current)setWorking(false)}
 async function pick(){
  if(!beginWork())return;
  try{
   const text=await readOfferFile();if(text===null||!alive.current)return;
   const parsed=parseOfferCSV(text);
   let saved:ImportMapping|null=null;try{saved=store!.mapping(parsed.headers)}catch{}
   setTable(parsed);setMapping(saved??parsed.mapping);setReview(false);setMatches({});setSelected({});setFocus(null);setMapField(null);
  }catch(e){if(alive.current)setMessage(e instanceof Error?e.message:'تعذر قراءة الملف.')}finally{endWork()}
 }
 function prepare(){
  if(!table||!mapping||disabled)return;
  try{store!.saveMapping(table.headers,mapping)}catch{setMessage('تعذر حفظ مطابقة الأعمدة.');return}
  setMatches({});setSelected({});setFocus(null);setResults([]);setReview(true);setMessage('');
 }
 function match(i:number,v:SharedCatalogueVariant){
  setMatches(old=>({...old,[i]:v}));setSelected(old=>({...old,[i]:true}));setFocus(null);setResults([]);setMessage('');
 }
 async function autoMatch(){
  if(!beginWork())return;
  try{
   const found:Record<number,SharedCatalogueVariant>={};
   for(let i=0;i<rows.length;i++){
    if(!alive.current)break;
    const row=rows[i]!;if(row.error||!row.gtin||matches[i])continue;
    const page=await access.client.storeSharedCatalogue(access.session,access.storeId,row.gtin);
    const exact=page.find(v=>v.gtin===row.gtin);if(exact)found[i]=exact;
   }
   if(alive.current){setMatches(old=>({...old,...found}));setSelected(old=>({...old,...Object.fromEntries(Object.keys(found).map(k=>[k,true]))}));
    setMessage('اكتملت مطابقة الباركود. راجع الصفوف قبل الاعتماد.');}
  }catch{if(alive.current)setMessage('تعذرت المطابقة. أعد المحاولة.')}finally{endWork()}
 }
 async function search(after=0){
  if(!beginWork())return;
  try{
   const q=after?term:query.trim();
   const page=await access.client.storeSharedCatalogue(access.session,access.storeId,q,after);
   if(alive.current){setResults(old=>after?[...old,...page]:page);setTerm(q)}
  }catch{if(alive.current)setMessage('تعذر البحث في الكتالوج.')}finally{endWork()}
 }
 async function run(){
  if(!beginWork())return;
  setRejected(false);setCancelConfirm(false);
  try{
   const outcome=await executeOfferImport(store!,
    input=>access.client.createStoreSharedCatalogueOffer(access.session,access.storeId,input),
    ()=>!alive.current||!authorized.current,p=>{if(alive.current)setProgress(p)},
    e=>e instanceof ServiceError&&[400,409].includes(e.status));
   if(alive.current){
    if(outcome==='complete')setMessage('اكتمل إنشاء العروض المعتمدة.');
    if(outcome==='rejected'){setRejected(true);setMessage('رُفض الصف الحالي. يمكنك إنهاء الدفعة بعد مراجعة العروض المؤكدة.')}
    if(outcome==='unknown')setMessage('لم تتأكد نتيجة الصف الحالي. أعد المحاولة لاستعادة النتيجة بالمرجع نفسه.');
   }
  }catch{if(alive.current)setMessage('تعذر حفظ التقدم. أعد المحاولة لاستعادة العملية نفسها.')}
  finally{endWork();if(alive.current){try{await onChanged()}catch{}}}
 }
 function approve(){
  if(disabled||!chosen.length||!supportsMerchantRequestId()||lock.current)return;
  try{
   const commands:ImportCommand[]=chosen.map(i=>{
    const row=rows[i]!,v=matches[i]!;
    const input={requestId:merchantRequestId(),variantId:v.variantId,unit:row.unit,priceMinor:row.priceMinor,
     currency:row.currency,stockQty:row.stockQty,available:row.available};
    if(!validSharedCatalogueOffer(input))throw Error('بيانات غير صالحة.');
    return {title:v.title+' · '+v.label,input};
   });
   store!.begin(commands);setProgress(store!.progress());setMessage('تم حفظ الصفوف المعتمدة. ابدأ التنفيذ عند الجاهزية.');
  }catch{setMessage('تعذر حفظ مراجع الاستعادة. لم يُرسل أي عرض.');}
 }
 function finish(){
  if(!progress||progress==='unavailable'||working||!store)return;
  try{store.finish();setProgress(null);setTable(null);setMapping(null);setReview(false);setMatches({});setSelected({});
   setRejected(false);setCancelConfirm(false);setMessage('تم إغلاق الدفعة.');}
  catch{setMessage('تعذر إغلاق الدفعة. أعد المحاولة.')}
 }
 return <Card gap="sm">
  <ItemTitle>استيراد عروض CSV</ItemTitle>
  <Body color="muted">حتى 100 صف و64 KiB. احفظ الباركود كنص للحفاظ على الأصفار الأولى.</Body>
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  {progress==='unavailable'||!store?<Banner tone="warning">تعذر فتح سياق الاستعادة. تحقق من الحساب والمتجر قبل الاستيراد.</Banner>:null}
  {progress&&progress!=='unavailable'?<Stack gap="sm">
   <Body role="status">تم تأكيد {progress.next} من {progress.count} عرضًا.</Body>
   {progress.next<progress.count?<Body>الصف التالي · {(()=>{try{return store!.command(progress.next).title}catch{return 'تعذر قراءة الصف'}})()}</Body>:null}
   {progress.next<progress.count?<Button disabled={disabled} onPress={()=>void run()}>تنفيذ أو استئناف الدفعة</Button>:
    <Button disabled={disabled} onPress={finish}>إغلاق الدفعة</Button>}
   {rejected?<Button variant="secondary" disabled={disabled} onPress={()=>setCancelConfirm(true)}>إنهاء بعد الرفض</Button>:null}
   {cancelConfirm&&rejected?<Button variant="secondary" disabled={disabled} onPress={finish}>تأكيد ترك الصفوف المتبقية</Button>:null}
  </Stack>:null}
  {!progress&&store?<Stack gap="sm">
   <Button variant="secondary" disabled={disabled} onPress={()=>void pick()}>اختيار ملف CSV</Button>
   {table&&mapping&&!review?<Stack gap="sm">
    <Body>طابق الأعمدة مع بيانات العرض.</Body>
    {importFields.map(k=><Stack key={k} gap="xs">
     <Button variant="secondary" disabled={disabled} onPress={()=>setMapField(mapField===k?null:k)}>
      {labels[k]} · {mapping[k]>=0?table.headers[mapping[k]]:'غير محدد'}</Button>
     {mapField===k?<><Button variant="ghost" onPress={()=>{setMapping({...mapping,[k]:-1});setMapField(null)}}>بدون عمود</Button>
      {table.headers.map((h,i)=><Button key={h} variant="ghost" onPress={()=>{setMapping({...mapping,[k]:i});setMapField(null)}}>{h}</Button>)}</>:null}
    </Stack>)}
    <Button disabled={disabled||rows.some(r=>r.error==='راجع مطابقة الأعمدة.')} onPress={prepare}>مراجعة الصفوف</Button>
   </Stack>:null}
   {review?<Stack gap="sm">
    <Button variant="secondary" disabled={disabled} onPress={()=>setReview(false)}>تعديل مطابقة الأعمدة</Button>
    <Button variant="secondary" disabled={disabled} onPress={()=>void autoMatch()}>مطابقة الباركود تلقائيًا</Button>
    {rows.map((r,i)=>{
     const v=matches[i],old=v?existing.get(v.variantId):undefined;
     return <Stack key={r.line} gap="xs">
      <Body emphasis="strong">صف {r.line} · {r.title}</Body>
      <Body>{r.unit} · {formatMoney(r.priceMinor,r.currency)} ({r.priceMinor} وحدة صغرى) · المخزون {r.stockQty} · {r.available?'متاح':'متوقف'}</Body>
      {r.error?<Banner tone="warning">{r.error}</Banner>:<>
       {v?<><Body>المطابقة · {v.title} · {v.brand} · {v.label}</Body>
        <Button variant="ghost" disabled={disabled} onPress={()=>{setMatches(old=>{const next={...old};delete next[i];return next});setSelected(old=>({...old,[i]:false}))}}>إزالة المطابقة</Button></>:null}
       {old?<><Body>العرض موجود بالفعل في المتجر.</Body><Button variant="secondary" disabled={disabled} onPress={()=>onEdit(old.id)}>تحرير العرض الموجود</Button></>:null}
       {v&&counts.get(v.variantId)!>1?<Banner tone="warning">المتغير مكرر في الملف.</Banner>:null}
       {eligible(i)?<Button variant={selected[i]?'tonal':'secondary'} selected={!!selected[i]} disabled={disabled}
        onPress={()=>setSelected(old=>({...old,[i]:!old[i]}))}>{selected[i]?'محدد للاعتماد':'تحديد للاعتماد'}</Button>:null}
       <Button variant="ghost" disabled={disabled} onPress={()=>{setFocus(i);setQuery(r.title);setResults([]);setTerm('')}}>بحث عن المطابقة</Button>
      </>}
      {focus===i?<Stack gap="sm">
       <Field label="اسم المنتج أو الباركود" value={query} onChangeText={setQuery} disabled={disabled}/>
       <Button disabled={disabled} onPress={()=>void search()}>بحث الكتالوج</Button>
       {results.map(v=><Button key={v.variantId} variant="secondary" disabled={disabled||!!r.gtin&&v.gtin!==r.gtin} onPress={()=>match(i,v)}>
        {v.title} · {v.brand} · {v.label} {v.gtin}</Button>)}
       {results.length>0&&results.length%50===0?<Button variant="ghost" disabled={disabled} onPress={()=>void search(results[results.length-1]!.variantId)}>المزيد</Button>:null}
       <Button variant="ghost" onPress={()=>setFocus(null)}>إغلاق البحث</Button>
      </Stack>:null}
     </Stack>;
    })}
    <Button disabled={disabled||!chosen.length} onPress={approve}>اعتماد إنشاء {chosen.length} عرضًا جديدًا بالأسعار والكميات المعروضة</Button>
   </Stack>:null}
  </Stack>:null}
 </Card>;
}
