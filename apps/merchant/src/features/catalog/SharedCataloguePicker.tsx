import {normalizeGTIN,ServiceError,validSharedCatalogueOffer,parseIntegerInput,type CatalogItem,type SharedCatalogueOfferInput,type SharedCatalogueVariant} from '@bthwani/api-client';
import {Banner,Body,Button,Field,Row,Stack} from '@bthwani/ui-expo/components';
import {useMemo,useRef,useState} from 'react';
import {Platform} from 'react-native';
import {nativeStockTransferEnvironment} from '../inventory/stock-transfer-slot';
import {nativeStockTransferStorage,webStockTransferStorage} from '../inventory/stock-transfer-storage';
import {merchantRequestId,supportsMerchantRequestId} from '../request-id';
import type {GTINAccess} from './GTINPanel';

function offerSlot(scope:string|undefined,storeId:number){
 if(!scope||!/^[a-f0-9]{64}$/.test(scope))return null;
 try{
  const environment=Platform.OS==='web'?'':nativeStockTransferEnvironment(process.env.EXPO_PUBLIC_API_URL??'',process.env.EXPO_PUBLIC_IDENTITY_URL??'');
  const key='bthwani.merchant.shared-catalogue.v1.'+(environment?environment+'.':'')+scope+'.'+storeId;
  const storage=Platform.OS==='web'?webStockTransferStorage:nativeStockTransferStorage;
  return {
   read:():SharedCatalogueOfferInput|null|'unavailable'=>{try{
    const raw=storage.read(key);if(raw===null)return null;
    const input=JSON.parse(raw) as SharedCatalogueOfferInput;
    return validSharedCatalogueOffer(input)?input:'unavailable';
   }catch{return 'unavailable'}},
   write:(input:SharedCatalogueOfferInput)=>{try{if(storage.read(key)!==null||!validSharedCatalogueOffer(input))return false;storage.write(key,JSON.stringify(input));return true}catch{return false}},
   clear:(id:string)=>{try{const raw=storage.read(key);if(raw&&JSON.parse(raw).requestId===id)storage.clear(key)}catch{}},
  };
 }catch{return null}
}

export function SharedCataloguePicker({access,blocked,onChanged,linkItem}:{access:GTINAccess;blocked:boolean;onChanged:()=>Promise<void>;linkItem?:CatalogItem}){
 const scope=access.client.context(access.session);
 const slot=useMemo(()=>offerSlot(scope,access.storeId),[scope,access.storeId]);
 const [pending,setPending]=useState<SharedCatalogueOfferInput|null|'unavailable'>(()=>linkItem?null:slot?.read()??(slot?null:'unavailable'));
 const [pendingIdentity,setPendingIdentity]=useState<SharedCatalogueVariant|null>(null);
 const [query,setQuery]=useState('');
 const [rows,setRows]=useState<SharedCatalogueVariant[]>([]);
 const [term,setTerm]=useState('');
 const [selected,setSelected]=useState<SharedCatalogueVariant|null>(null);
 const [unit,setUnit]=useState('قطعة');
 const [price,setPrice]=useState('');
 const [currency,setCurrency]=useState('YER');
 const [qty,setQty]=useState('1');
 const [available,setAvailable]=useState(true);
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState('');
 const lock=useRef(false);
 async function search(after=0){
  if(lock.current||!access.active)return;
  lock.current=true;setBusy(true);setError('');
  try{
   const q=after?term:(normalizeGTIN(query)??query.trim());
   const data=await access.client.storeSharedCatalogue(access.session,access.storeId,q,after);
   setRows(old=>after?[...old,...data]:data);setTerm(q);setSelected(null);
  }catch{setError('تعذر تحميل الكتالوج المشترك.')}finally{lock.current=false;setBusy(false)}
 }
 async function submit(){
  if(lock.current||blocked||!access.active||!slot||pending==='unavailable')return;
  const p=parseIntegerInput(price,0,Number.MAX_SAFE_INTEGER),n=parseIntegerInput(qty,0,2147483647);
  let input=pending;
  if(!input){
   if(!selected||p===null||n===null||!supportsMerchantRequestId())return;
   input={requestId:merchantRequestId(),variantId:selected.variantId,unit:unit.trim(),priceMinor:p,currency:currency.trim(),stockQty:n,available};
   if(!validSharedCatalogueOffer(input))return;
   if(!slot.write(input)){setError('تعذر حفظ مرجع العملية للاستعادة.');return}
   setPending(input);
  }
  lock.current=true;setBusy(true);setError('');
  try{
   await access.client.createStoreSharedCatalogueOffer(access.session,access.storeId,input);
   slot.clear(input.requestId);setPending(null);setSelected(null);setPrice('');setQty('1');setAvailable(true);
   try{await onChanged()}catch{setError('تم الحفظ. تعذر تحديث قائمة الأصناف، حدّثها لاحقًا.')}
  }catch(e){
   if(e instanceof ServiceError&&[400,404,409].includes(e.status)){
    slot.clear(input.requestId);setPending(null);
    setError(e.status===409?'هذا المتغير مرتبط بالمتجر بالفعل أو توجد بيانات متعارضة.':'تعذر قبول بيانات العرض.');
   }else setError('لم تتأكد النتيجة. أعد تأكيد العملية نفسها لاستعادة نتيجتها.');
  }finally{lock.current=false;setBusy(false)}
 }
 async function link(){
  const chosen=pendingIdentity??selected;
  if(!linkItem||!chosen||lock.current||blocked||!access.active)return;
  lock.current=true;setBusy(true);setError('');setPendingIdentity(chosen);
  try{
   await access.client.linkStoreSharedIdentity(access.session,access.storeId,linkItem.id,chosen.variantId,linkItem.revision);
   setPendingIdentity(null);setSelected(null);
   try{await onChanged()}catch{setError('تم الربط. تعذر تحديث القائمة.')}
  }catch(e){
   if(e instanceof ServiceError&&[400,404,409].includes(e.status)){
    setPendingIdentity(null);setError('تعذر الربط. راجع نسخة الصنف والباركود والمتغير المختار.');
   }else setError('لم تتأكد نتيجة الربط. أعد تأكيد الربط نفسه.');
  }finally{lock.current=false;setBusy(false)}
 }
 const p=parseIntegerInput(price,0,Number.MAX_SAFE_INTEGER),n=parseIntegerInput(qty,0,2147483647);
 const canSave=!!pending&&pending!=='unavailable'||!!selected&&p!==null&&n!==null&&!!unit.trim()&&/^[A-Z]{3}$/.test(currency.trim());
 return <Stack gap="sm">
  <Body>{linkItem?'اختر الهوية المطابقة للصنف الحالي. تبقى عروض المتجر ومخزونه وطلباته السابقة محفوظة.':'ابحث عن منتج موحّد وأضفه إلى متجرك بسعر ومخزون مستقلين.'}</Body>
  {error?<Banner tone="warning">{error}</Banner>:null}
  {pending==='unavailable'?<Banner tone="warning">تعذر قراءة مرجع العملية السابقة. لا تبدأ عملية جديدة حتى تستعيد سياق الحساب.</Banner>:null}
  {pending&&pending!=='unavailable'?<Button disabled={busy||blocked} onPress={()=>void submit()}>إعادة تأكيد إضافة المتغير #{pending.variantId}</Button>:null}
  {!pending?<>
   <Field label="اسم المنتج أو الباركود" value={query} onChangeText={setQuery} disabled={busy||blocked||!!pendingIdentity}/>
   <Button variant="secondary" disabled={busy||blocked||!!pendingIdentity} onPress={()=>void search()}>بحث في الكتالوج المشترك</Button>
   {rows.map(row=><Button key={row.variantId} variant={selected?.variantId===row.variantId?'tonal':'ghost'} disabled={busy||blocked||!!pendingIdentity}
    onPress={()=>{setSelected(row);setError('')}}>{row.title} · {row.brand} · {row.label}{row.gtin?' · '+row.gtin:''}</Button>)}
   {rows.length>0&&rows.length%50===0?<Button variant="secondary" disabled={busy||blocked} onPress={()=>void search(rows[rows.length-1]!.variantId)}>تحميل المزيد</Button>:null}
   {selected&&linkItem?<Stack gap="sm">
    <Body>{linkItem.title} ← {selected.title} · {selected.label}</Body>
    <Body>تحقق من تطابق المنتج والعبوة والباركود قبل الربط. ستتغير الهوية المعروضة لجميع عروض هذا الصنف.</Body>
    <Button disabled={busy||blocked} onPress={()=>void link()}>{pendingIdentity?'إعادة تأكيد الربط':'تأكيد ربط الصنف'}</Button>
   </Stack>:selected?<Stack gap="sm">
    <Body>{selected.title} · {selected.label}</Body>
    <Field label="وحدة البيع" value={unit} onChangeText={setUnit} disabled={busy||blocked}/>
    <Field label="السعر بالوحدة الصغرى للعملة" keyboardType="numeric" value={price} onChangeText={setPrice} disabled={busy||blocked}/>
    <Field label="العملة" value={currency} onChangeText={setCurrency} disabled={busy||blocked}/>
    <Field label="المخزون الأولي" keyboardType="numeric" value={qty} onChangeText={setQty} disabled={busy||blocked}/>
    <Row gap="sm"><Button variant="secondary" selected={available} disabled={busy||blocked} onPress={()=>setAvailable(v=>!v)}>{available?'متاح للبيع':'غير متاح للبيع'}</Button></Row>
    <Button disabled={busy||blocked||!canSave} onPress={()=>void submit()}>إضافة إلى المتجر</Button>
   </Stack>:null}
  </>:null}
 </Stack>;
}
