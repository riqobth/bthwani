import { parseIntegerInput, ServiceError, validBundleRecipeInput, type BundleRecipe, type BundleRecipeInput, type CatalogItem } from '@bthwani/api-client';
import { Banner, Body, Button, Card, Field, ItemTitle, Row, Stack } from '@bthwani/ui/components';
import { useEffect, useMemo, useRef, useState } from 'react';
import { Platform } from 'react-native';
import { merchantRequestId, supportsMerchantRequestId } from '../../../commands/request-id';
import { nativeCommandEnvironment } from '../../../commands/command-slot';
import { nativeCommandStorage, webCommandStorage } from '../../../commands/command-storage';
import { bundleRecipeSlot } from './bundle-recipe-slot';
import { BundleAssemblyControl } from '../../inventory/bundles/BundleAssemblyControl';
import { BundlePublicationControl } from './BundlePublicationControl';
import { filterCatalog } from '../catalog-list';
import type { GTINAccess } from '../identity/GTINLookup';

export function BundleAvailabilityPreview({items,access,onChanged}:{items:CatalogItem[];access:GTINAccess;onChanged:()=>Promise<void>}){
 const stamp=JSON.stringify(items.map(i=>[i.id,i.revision,i.available,i.stockQty]));
 return <Preview key={stamp} items={items} access={access} onChanged={onChanged}/>;
}
function Preview({items,access,onChanged}:{items:CatalogItem[];access:GTINAccess;onChanged:()=>Promise<void>}){
 const slot=useMemo(()=>{
  const scope=access.client.context(access.session);
  if(!scope||!/^[a-f0-9]{64}$/.test(scope))return null;
  try{
   const env=Platform.OS==='web'?undefined:nativeCommandEnvironment(process.env.EXPO_PUBLIC_API_URL??'',process.env.EXPO_PUBLIC_IDENTITY_URL??'');
   return bundleRecipeSlot(scope,access.storeId,Platform.OS==='web'?webCommandStorage:nativeCommandStorage,env);
  }catch{return null}
 },[access.client,access.session,access.storeId]);
 const [pending,setPending]=useState<BundleRecipeInput|'unavailable'|null>(()=>slot?.read()??null);
 const [name,setName]=useState(()=>pending&&pending!=='unavailable'?pending.name:'');
 const [query,setQuery]=useState('');
 const [selected,setSelected]=useState<{id:number;raw:string}[]>(()=>pending&&pending!=='unavailable'?
  pending.components.map(c=>({id:c.itemId,raw:String(c.quantity)})):[]);
 const [recipes,setRecipes]=useState<BundleRecipe[]|null>(null);
 const [more,setMore]=useState(false);
 const [assemblyId,setAssemblyId]=useState<string|null>(null);
 const [publicationId,setPublicationId]=useState<string|null>(null);
 const [message,setMessage]=useState('');
 const [saving,setSaving]=useState(false);
 const writeLock=useRef(false);
 const [loading,setLoading]=useState(false);
 const [capacity,setCapacity]=useState<number|null>(null);
 const [error,setError]=useState(false);
 const [busy,setBusy]=useState(false);
 const generation=useRef(0);
 useEffect(()=>()=>{generation.current++},[]);
 const matches=filterCatalog(items.filter(i=>i.available&&!selected.some(s=>s.id===i.id)),query);
 const components=selected.map(s=>({itemId:s.id,quantity:parseIntegerInput(s.raw,1,10000)}));
 const valid=components.length>0&&components.every(c=>c.quantity!==null);
 const input=valid?{requestId:pending&&pending!=='unavailable'?pending.requestId:'00000000-0000-4000-8000-000000000001',
  name:name.trim(),components:components.flatMap(c=>c.quantity!==null?[{itemId:c.itemId,quantity:c.quantity}]:[])}:null;
 const locked=!!pending;
 async function save(){
  if(writeLock.current||!slot||pending==='unavailable'||!access.active)return;
  let command=pending;
  if(!command){
   if(!input||!validBundleRecipeInput(input)||!supportsMerchantRequestId())return;
   command={...input,requestId:merchantRequestId()};
   if(!slot.write(command)){setMessage('تعذّر حفظ محاولة آمنة. لم يُرسل الطلب.');return}
   setPending(command);
  }
  writeLock.current=true;setSaving(true);setMessage('');
  try{
   const saved=await access.client.saveBundleRecipe(access.session,access.storeId,command);
   slot.remove(command.requestId);setPending(null);setRecipes(old=>[saved,...(old??[]).filter(r=>r.id!==saved.id)]);
   setMore(false);setName('');setSelected([]);setCapacity(null);setMessage('حُفظت مسودة الحزمة.');
  }catch(e){
   if(e instanceof ServiceError&&[400,409].includes(e.status)){
    slot.remove(command.requestId);setPending(null);setMessage('لم تُقبل المسودة. تحقق من العروض وأعد المحاولة.');
   }else setMessage('لم تتأكد النتيجة. أعد تأكيد المسودة نفسها لاستعادة النتيجة.');
  }finally{writeLock.current=false;setSaving(false)}
 }
 async function loadRecipes(append=false){
  if(loading||saving)return;
  setLoading(true);setMessage('');
  try{
   const after=append?recipes?.at(-1)?.id:undefined;
   const rows=await access.client.bundleRecipes(access.session,access.storeId,after);
   setRecipes(old=>append&&old?[...old,...rows]:rows);setMore(rows.length===50);
  }catch{setMessage('تعذّر تحميل المسودات. أعد المحاولة.')}
  finally{setLoading(false)}
 }
 function change(next:typeof selected){
  generation.current++;setSelected(next);setCapacity(null);setError(false);setBusy(false);setMessage('');
 }
 async function preview(){
  if(!valid||busy||!access.active)return;
  const token=++generation.current;
  setBusy(true);setError(false);setCapacity(null);
  try{
   const value=await access.client.previewBundleAvailability(access.session,access.storeId,
    components.flatMap(c=>c.quantity!==null?[{itemId:c.itemId,quantity:c.quantity}]:[]));
   if(token===generation.current)setCapacity(value);
  }catch{if(token===generation.current)setError(true)}
  finally{if(token===generation.current)setBusy(false)}
 }
 return <Card gap="sm">
  <ItemTitle>معاينة توفر الحزمة</ItemTitle>
  <Body color="muted">اختر عروضًا وكمياتها لكل حزمة. التقدير للمخزون المركزي الصالح حاليًا، ولا يحجز أي كمية.</Body>
  <Field label="البحث عن عروض الحزمة" value={query} onChangeText={setQuery}/>
  {matches.slice(0,10).map(i=><Button key={i.id} variant="secondary" disabled={busy||locked||selected.length>=50}
   onPress={()=>change([...selected,{id:i.id,raw:'1'}])}>إضافة للحزمة — {i.title} ({i.id})</Button>)}
  {matches.length>10?<Body color="muted">ضيّق البحث لعرض نتائج إضافية.</Body>:null}
  {matches.length===0?<Body role="status">لا توجد عروض مطابقة.</Body>:null}
  {selected.map(s=><Stack key={s.id} gap="xs">
   <ItemTitle>{items.find(i=>i.id===s.id)?.title} ({s.id})</ItemTitle>
   <Field label={'الكمية لكل حزمة — '+s.id} keyboardType="numeric" value={s.raw} disabled={busy||locked}
    onChangeText={raw=>change(selected.map(v=>v.id===s.id?{...v,raw}:v))}/>
   <Button variant="ghost" disabled={busy||locked} onPress={()=>change(selected.filter(v=>v.id!==s.id))}>إزالة من الحزمة — {s.id}</Button>
  </Stack>)}
  <Row><Button disabled={!valid||busy||!access.active} onPress={()=>void preview()}>حساب توفر الحزمة</Button></Row>
  {error?<Banner tone="warning" role="alert">تعذّر حساب التوفر. حدّث الكتالوج أو أعد المحاولة.</Banner>:null}
  {capacity!==null?<Banner tone="info" role="status">عدد الحزم الممكنة حاليًا · {capacity}</Banner>:null}
  <Field label="اسم مسودة الحزمة" value={name} maxLength={120} disabled={locked||saving}
   onChangeText={v=>{setName(v);setMessage('')}}/>
  {pending==='unavailable'?<Banner tone="warning">تعذّر قراءة محاولة الحفظ السابقة. لا يمكن بدء حفظ جديد في هذا السياق.</Banner>:null}
  <Button disabled={saving||!slot||pending==='unavailable'||(!pending&&(!input||!validBundleRecipeInput(input)||!supportsMerchantRequestId()))}
   onPress={()=>void save()}>{pending&&pending!=='unavailable'?'إعادة تأكيد المسودة':'حفظ مسودة الحزمة'}</Button>
  <Button variant="secondary" disabled={loading||saving} onPress={()=>void loadRecipes()}>عرض المسودات المحفوظة</Button>
  {recipes?.length===0?<Body role="status">لا توجد مسودات محفوظة.</Body>:null}
  {recipes?.map(r=><Stack key={r.id} gap="xs">
   <ItemTitle>{r.name}</ItemTitle>
   <Body color="muted">{r.components.map(c=>(items.find(i=>i.id===c.itemId)?.title??String(c.itemId))+' × '+c.quantity).join(' · ')}</Body>
   <Button variant="secondary" disabled={saving} onPress={()=>setAssemblyId(r.id)}>تجميع الحزمة {r.name}</Button>
   <Button variant="secondary" disabled={saving} onPress={()=>setPublicationId(r.id)}>إدارة نشر {r.name}</Button>
   <Button variant="ghost" disabled={locked||busy||saving} onPress={()=>{
    change(r.components.map(c=>({id:c.itemId,raw:String(c.quantity)})));setName(r.name);
   }}>فتح مكونات {r.name}</Button>
  </Stack>)}
  <BundleAssemblyControl access={access} items={items} recipe={recipes?.find(r=>r.id===assemblyId)??null} onClose={()=>setAssemblyId(null)} onChanged={onChanged}/>
  <BundlePublicationControl access={access} recipeId={publicationId} onSelect={setPublicationId}/>
  {more?<Button variant="secondary" disabled={loading||saving} onPress={()=>void loadRecipes(true)}>تحميل مسودات إضافية</Button>:null}
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
 </Card>;
}
