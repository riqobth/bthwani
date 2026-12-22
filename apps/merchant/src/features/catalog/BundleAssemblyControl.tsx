import {useEffect,useMemo,useRef,useState} from 'react';
import {Platform} from 'react-native';
import {parseIntegerInput,ServiceError,validBundleAssemblyInput,validDraftText,type BundleAssemblyInput,type BundleAssemblyReceipt,type BundleRecipe,type CatalogItem,type StoreBranch} from '@bthwani/api-client';
import {Banner,Body,Button,Field,ItemTitle,Stack} from '@bthwani/ui-expo/components';
import {createCommandSlot} from '../command-slot';
import {merchantRequestId,supportsMerchantRequestId} from '../request-id';
import {nativeStockTransferEnvironment} from '../inventory/stock-transfer-slot';
import {nativeStockTransferStorage,webStockTransferStorage} from '../inventory/stock-transfer-storage';
import {filterCatalog} from './catalog-list';
import type {GTINAccess} from './GTINLookup';

function assemblySlot(access:GTINAccess){
 const scope=access.client.context(access.session);
 if(!scope||!/^[a-f0-9]{64}$/.test(scope))return null;
 try{
  const env=Platform.OS==='web'?undefined:nativeStockTransferEnvironment(process.env.EXPO_PUBLIC_API_URL??'',process.env.EXPO_PUBLIC_IDENTITY_URL??'');
  const storage=Platform.OS==='web'?webStockTransferStorage:nativeStockTransferStorage;
  return createCommandSlot<BundleAssemblyInput>({
   prefix:'bthwani.merchant.bundle-assembly.v1.',
   scope,
   entityKey:access.storeId,
   storage,
   environment:env,
   validate:validBundleAssemblyInput,
   requestId:v=>v.requestId,
   requireEmpty:true,
  });
 }catch{return null}
}
export function BundleAssemblyControl({access,items,recipe,onClose,onChanged}:{access:GTINAccess;items:CatalogItem[];recipe:BundleRecipe|null;onClose:()=>void;onChanged:()=>Promise<void>}){
 const slot=useMemo(()=>assemblySlot(access),[access]);
 const [pending,setPending]=useState<BundleAssemblyInput|'unavailable'|null>(()=>slot?.read()??null);
 const [output,setOutput]=useState<number|null>(null);
 const [raw,setRaw]=useState('1');
 const [lotCode,setLotCode]=useState('');
 const [branches,setBranches]=useState<StoreBranch[]|null>(null);
 const [branch,setBranch]=useState<string>();
 const [loadingBranches,setLoadingBranches]=useState(false);
 const [branchError,setBranchError]=useState(false);
 const [estimate,setEstimate]=useState<{key:string;count:number}|null>(null);
 const [estimateError,setEstimateError]=useState<string|null>(null);
 const [estimateAttempt,setEstimateAttempt]=useState(0);
 const estimateKey=recipe?recipe.id+':'+(branch??'central')+':'+estimateAttempt:null;
 useEffect(()=>{
  if(!recipe||!access.active||pending||!estimateKey)return;
  let live=true;
  setEstimate(null);setEstimateError(null);
  void access.client.previewBundleAvailability(access.session,access.storeId,recipe.components,branch)
   .then(count=>{if(live)setEstimate({key:estimateKey,count})},
    ()=>{if(live)setEstimateError(estimateKey)});
  return ()=>{live=false};
 },[access.client,access.session,access.storeId,access.active,recipe,branch,pending,estimateKey]);
 async function loadBranches(){
  setLoadingBranches(true);setBranchError(false);
  try{setBranches(await access.client.storeBranches(access.session,access.storeId))}
  catch{setBranchError(true);setBranches(null)}
  finally{setLoadingBranches(false)}
 }
 const branchName=branches?.find(b=>b.id===branch&&b.enabled)?.name;
 const [query,setQuery]=useState('');
 const [confirm,setConfirm]=useState(false);
 const [busy,setBusy]=useState(false);
 const [message,setMessage]=useState('');
 const [trace,setTrace]=useState<BundleAssemblyReceipt['lotTrace']>();
 const lock=useRef(false);
 const bundles=parseIntegerInput(raw,1,10000);
 const code=lotCode.trim();
 const codeValid=!code||(Array.from(code).length<=80&&validDraftText(code));
 const candidates=items.filter(i=>i.available&&!recipe?.components.some(c=>c.itemId===i.id));
 const matches=/^\d+$/.test(query.trim())?candidates.filter(i=>String(i.id)===query.trim()):filterCatalog(candidates,query);
 async function submit(){
  if(lock.current||!slot||pending==='unavailable'||!access.active)return;
  let command=pending;
  if(!command){
   if(!recipe||!output||!bundles||!confirm||!codeValid||(branch&&!branchName)||!supportsMerchantRequestId())return;
   command={requestId:merchantRequestId(),recipeId:recipe.id,outputItemId:output,bundles,...(code?{outputLotCode:code}:{}),...(branch?{branchId:branch}:{})};
   if(!slot.write(command)){setMessage('تعذّر حفظ محاولة آمنة. لم يُرسل الطلب.');return}
   setPending(command);
  }
  lock.current=true;setBusy(true);setMessage('');
  try{
   const receipt=await access.client.assembleStoreBundle(access.session,access.storeId,command);
   slot.remove(command.requestId);setPending(null);setConfirm(false);setOutput(null);setRaw('1');setLotCode('');setBranch(undefined);
   setTrace(receipt.lotTrace);
   setMessage('تم تأكيد التجميع · '+receipt.bundles+' حزمة.'+(receipt.lotTrace?' الدفعة '+receipt.lotTrace.output.code+' · الصلاحية '+receipt.lotTrace.output.expiresOn:''));
   try{await onChanged()}catch{setMessage('تم تأكيد التجميع. حدّث الكتالوج لعرض المخزون الحالي.')}
  }catch(e){
   if(e instanceof ServiceError&&[400,409].includes(e.status)){
    slot.remove(command.requestId);setPending(null);setConfirm(false);
    setMessage('تعذّر التجميع. تحقق من كميات المكونات وصلاحيتها ورمز دفعة الناتج واختلاف صنفه.');
   }else setMessage('لم تتأكد النتيجة. أعد تأكيد محاولة التجميع نفسها.');
  }finally{lock.current=false;setBusy(false)}
 }
 if(!recipe&&!pending&&!message)return null;
 return <Stack gap="sm">
  <ItemTitle>تجميع الحزمة المخزنة</ItemTitle>
  {pending==='unavailable'?<Banner tone="warning">تعذّر قراءة محاولة التجميع السابقة.</Banner>:null}
  {pending&&pending!=='unavailable'?<Stack gap="xs">
   <Body>المسودة {pending.recipeId} · الناتج {pending.outputItemId} · العدد {pending.bundles} · الموقع {pending.branchId??'المخزون المركزي'}{pending.outputLotCode?' · الدفعة '+pending.outputLotCode:''}</Body>
   <Button disabled={busy} onPress={()=>void submit()}>إعادة تأكيد التجميع</Button>
  </Stack>:recipe?<Stack gap="sm">
   <Body>{recipe.name} · اختر موقع التجميع وعرضًا مستقلًا لاستلام الناتج.</Body>
   <Button variant="secondary" selected={!branch} disabled={busy||confirm} onPress={()=>setBranch(undefined)}>المخزون المركزي</Button>
   {branches?.filter(b=>b.enabled).map(b=><Button key={b.id} variant="secondary" selected={branch===b.id} disabled={busy||confirm}
    onPress={()=>setBranch(b.id)}>{b.name}</Button>)}
   {!branches?<Button variant="ghost" disabled={busy||confirm||loadingBranches} onPress={()=>void loadBranches()}>تحميل مواقع الفروع</Button>:null}
   {branchError?<Banner tone="warning">تعذّر تحميل الفروع. يمكنك إعادة المحاولة أو التجميع في المخزون المركزي.</Banner>:null}
   {estimate?.key===estimateKey?<Body role="status">عدد الحزم المقدّر في الموقع · {estimate.count}</Body>:null}
   {estimateError===estimateKey?<Banner tone="warning">تعذّر حساب التوفر في الموقع المحدد.</Banner>:null}
   <Body color="muted">التقدير يستبعد الدفعات المنتهية. التجميع المتتبع يتطلب دفعات مؤرخة صالحة.</Body>
   <Button variant="ghost" disabled={busy||confirm} onPress={()=>setEstimateAttempt(n=>n+1)}>تحديث تقدير الموقع</Button>
   <Field label="البحث عن عرض الناتج" value={query} disabled={busy||confirm} onChangeText={setQuery}/>
   {matches.slice(0,10).map(i=><Button key={i.id} variant="secondary" selected={output===i.id} disabled={busy||confirm}
    onPress={()=>setOutput(i.id)}>ناتج التجميع — {i.title} ({i.id})</Button>)}
   {matches.length>10?<Body>ضيّق البحث لعرض نتائج إضافية.</Body>:null}
   {output?<Body>الناتج المختار · {items.find(i=>i.id===output)?.title} ({output})</Body>:null}
   <Field label="عدد الحزم للتجميع" keyboardType="numeric" value={raw} disabled={busy||confirm} onChangeText={setRaw}/>
   <Field label="رمز دفعة الناتج (اختياري للمكونات المتتبعة)" value={lotCode} disabled={busy||confirm} onChangeText={setLotCode}/>
   <Body color="muted">عند إدخال رمز جديد، تُستخدم دفعات المكونات المؤرخة الأقرب انتهاءً، وتُحفظ أقرب صلاحية للناتج.</Body>
   {bundles?<Body>{recipe.components.map(c=>(items.find(i=>i.id===c.itemId)?.title??String(c.itemId))+' × '+c.quantity*bundles).join(' · ')}</Body>:null}
   {confirm?<Banner tone="warning">سيُخصم المخزون المبيّن وتُضاف {bundles} حزمة إلى عرض الناتج في {branchName??'المخزون المركزي'}.{code?' دفعة الناتج '+code+'.':''}</Banner>:null}
   {confirm?<Button disabled={busy||!!pending||!slot} onPress={()=>void submit()}>تأكيد تسجيل التجميع</Button>:
    <Button disabled={!output||!bundles||!codeValid||!!(branch&&!branchName)||busy||!!pending||!slot||!supportsMerchantRequestId()} onPress={()=>setConfirm(true)}>مراجعة التجميع</Button>}
   {confirm?<Button variant="ghost" onPress={()=>setConfirm(false)}>تعديل التجميع</Button>:null}
   <Button variant="ghost" disabled={busy} onPress={()=>{setConfirm(false);setOutput(null);onClose()}}>إغلاق التجميع</Button>
  </Stack>:null}
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  {trace?<Stack gap="xs">
   <Body>دفعة الناتج {trace.output.code} · الصلاحية {trace.output.expiresOn}</Body>
   {trace.inputs.map(lot=><Body key={lot.lotId}>دفعة المكوّن {lot.code} · {lot.quantity} · الصلاحية {lot.expiresOn}</Body>)}
  </Stack>:null}
 </Stack>;
}
