import {useMemo,useRef,useState} from 'react';
import {Platform} from 'react-native';
import {parseIntegerInput,ServiceError,validBundleAssemblyInput,type BundleAssemblyInput,type BundleRecipe,type CatalogItem} from '@bthwani/api-client';
import {Banner,Body,Button,Field,ItemTitle,Stack} from '@bthwani/ui-expo/components';
import {merchantRequestId,supportsMerchantRequestId} from '../request-id';
import {nativeStockTransferEnvironment} from '../inventory/stock-transfer-slot';
import {nativeStockTransferStorage,webStockTransferStorage} from '../inventory/stock-transfer-storage';
import {filterCatalog} from './catalog-list';
import type {GTINAccess} from './GTINLookup';

function assemblySlot(access:GTINAccess){
 const scope=access.client.context(access.session);
 if(!scope||!/^[a-f0-9]{64}$/.test(scope))return null;
 try{
  const env=Platform.OS==='web'?'':nativeStockTransferEnvironment(process.env.EXPO_PUBLIC_API_URL??'',process.env.EXPO_PUBLIC_IDENTITY_URL??'');
  const storage=Platform.OS==='web'?webStockTransferStorage:nativeStockTransferStorage;
  const key='bthwani.merchant.bundle-assembly.v1.'+(env?'native.'+env+'.':'')+scope+'.'+access.storeId;
  const read=():BundleAssemblyInput|'unavailable'|null=>{
   try{const raw=storage.read(key);if(!raw)return null;const value:unknown=JSON.parse(raw);return validBundleAssemblyInput(value)?value:'unavailable'}catch{return 'unavailable'}
  };
  return {read,write:(v:BundleAssemblyInput)=>{try{if(read()!==null||!validBundleAssemblyInput(v))return false;storage.write(key,JSON.stringify(v));return true}catch{return false}},
   remove:(id:string)=>{const v=read();if(v&&v!=='unavailable'&&v.requestId===id){try{storage.clear(key)}catch{}}}};
 }catch{return null}
}
export function BundleAssemblyControl({access,items,recipe,onClose,onChanged}:{access:GTINAccess;items:CatalogItem[];recipe:BundleRecipe|null;onClose:()=>void;onChanged:()=>Promise<void>}){
 const slot=useMemo(()=>assemblySlot(access),[access]);
 const [pending,setPending]=useState<BundleAssemblyInput|'unavailable'|null>(()=>slot?.read()??null);
 const [output,setOutput]=useState<number|null>(null);
 const [raw,setRaw]=useState('1');
 const [query,setQuery]=useState('');
 const [confirm,setConfirm]=useState(false);
 const [busy,setBusy]=useState(false);
 const [message,setMessage]=useState('');
 const lock=useRef(false);
 const bundles=parseIntegerInput(raw,1,10000);
 const candidates=items.filter(i=>i.available&&!recipe?.components.some(c=>c.itemId===i.id));
 const matches=/^\d+$/.test(query.trim())?candidates.filter(i=>String(i.id)===query.trim()):filterCatalog(candidates,query);
 async function submit(){
  if(lock.current||!slot||pending==='unavailable'||!access.active)return;
  let command=pending;
  if(!command){
   if(!recipe||!output||!bundles||!confirm||!supportsMerchantRequestId())return;
   command={requestId:merchantRequestId(),recipeId:recipe.id,outputItemId:output,bundles};
   if(!slot.write(command)){setMessage('تعذّر حفظ محاولة آمنة. لم يُرسل الطلب.');return}
   setPending(command);
  }
  lock.current=true;setBusy(true);setMessage('');
  try{
   const receipt=await access.client.assembleStoreBundle(access.session,access.storeId,command);
   slot.remove(command.requestId);setPending(null);setConfirm(false);setOutput(null);setRaw('1');
   setMessage('تم تأكيد التجميع · '+receipt.bundles+' حزمة.');
   try{await onChanged()}catch{setMessage('تم تأكيد التجميع. حدّث الكتالوج لعرض المخزون الحالي.')}
  }catch(e){
   if(e instanceof ServiceError&&[400,409].includes(e.status)){
    slot.remove(command.requestId);setPending(null);setConfirm(false);
    setMessage('تعذّر التجميع. تحقق من المخزون المركزي غير المتتبع ومن اختلاف صنف الناتج.');
   }else setMessage('لم تتأكد النتيجة. أعد تأكيد محاولة التجميع نفسها.');
  }finally{lock.current=false;setBusy(false)}
 }
 if(!recipe&&!pending&&!message)return null;
 return <Stack gap="sm">
  <ItemTitle>تجميع الحزمة المخزنة</ItemTitle>
  {pending==='unavailable'?<Banner tone="warning">تعذّر قراءة محاولة التجميع السابقة.</Banner>:null}
  {pending&&pending!=='unavailable'?<Stack gap="xs">
   <Body>المسودة {pending.recipeId} · الناتج {pending.outputItemId} · العدد {pending.bundles}</Body>
   <Button disabled={busy} onPress={()=>void submit()}>إعادة تأكيد التجميع</Button>
  </Stack>:recipe?<Stack gap="sm">
   <Body>{recipe.name} · اختر عرضًا مستقلًا لاستلام الناتج في المخزون المركزي.</Body>
   <Field label="البحث عن عرض الناتج" value={query} disabled={busy||confirm} onChangeText={setQuery}/>
   {matches.slice(0,10).map(i=><Button key={i.id} variant="secondary" selected={output===i.id} disabled={busy||confirm}
    onPress={()=>setOutput(i.id)}>ناتج التجميع — {i.title} ({i.id})</Button>)}
   {matches.length>10?<Body>ضيّق البحث لعرض نتائج إضافية.</Body>:null}
   {output?<Body>الناتج المختار · {items.find(i=>i.id===output)?.title} ({output})</Body>:null}
   <Field label="عدد الحزم للتجميع" keyboardType="numeric" value={raw} disabled={busy||confirm} onChangeText={setRaw}/>
   {bundles?<Body>{recipe.components.map(c=>(items.find(i=>i.id===c.itemId)?.title??String(c.itemId))+' × '+c.quantity*bundles).join(' · ')}</Body>:null}
   {confirm?<Banner tone="warning">سيُخصم المخزون المبيّن وتُضاف {bundles} حزمة إلى عرض الناتج.</Banner>:null}
   {confirm?<Button disabled={busy||!!pending||!slot} onPress={()=>void submit()}>تأكيد تسجيل التجميع</Button>:
    <Button disabled={!output||!bundles||busy||!!pending||!slot||!supportsMerchantRequestId()} onPress={()=>setConfirm(true)}>مراجعة التجميع</Button>}
   {confirm?<Button variant="ghost" onPress={()=>setConfirm(false)}>تعديل التجميع</Button>:null}
   <Button variant="ghost" disabled={busy} onPress={()=>{setConfirm(false);setOutput(null);onClose()}}>إغلاق التجميع</Button>
  </Stack>:null}
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
 </Stack>;
}
