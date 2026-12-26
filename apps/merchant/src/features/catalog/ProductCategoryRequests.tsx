import {useCallback,useEffect,useMemo,useRef,useState} from 'react';
import {Platform} from 'react-native';
import {Banner,Body,Button,Field,Stack} from '@bthwani/ui-expo/components';
import {productCategoryTree,ServiceError,type ProductCategoryRequest,type ProductCategoryRequestCreate,type PublicProductCategory} from '@bthwani/api-client';
import {merchantRequestId,supportsMerchantRequestId} from '../request-id';
import {nativeStockTransferEnvironment} from '../inventory/stock-transfer-slot';
import {nativeStockTransferStorage,webStockTransferStorage} from '../inventory/stock-transfer-storage';
import type {GTINAccess} from './GTINLookup';

export function ProductCategoryRequests({access}:{access:GTINAccess}){
 const slot=useMemo(()=>{
  const scope=access.client.context(access.session);
  if(!scope||!/^[a-f0-9]{64}$/.test(scope))return null;
  try{
   const env=Platform.OS==='web'?'':nativeStockTransferEnvironment(process.env.EXPO_PUBLIC_API_URL??'',process.env.EXPO_PUBLIC_IDENTITY_URL??'');
   const storage=Platform.OS==='web'?webStockTransferStorage:nativeStockTransferStorage;
   const key='bthwani.merchant.category-request.v1.'+(env?env+'.':'')+scope+'.'+access.storeId;
   return {read:()=>storage.read(key),write:(value:string)=>{if(storage.read(key)!==null)throw Error('pending');storage.write(key,value)},
    clear:(id:string)=>{try{const raw=storage.read(key);if(raw&&JSON.parse(raw).requestId===id)storage.clear(key)}catch{}}};
  }catch{return null}
 },[access]);
 const [pending,setPending]=useState<ProductCategoryRequestCreate|null>(()=>{try{const raw=slot?.read();return raw?JSON.parse(raw):null}catch{return null}});
 const [open,setOpen]=useState(false),[busy,setBusy]=useState(false),[message,setMessage]=useState('');
 const [name,setName]=useState(''),[parent,setParent]=useState<number|null>(null);
 const [categories,setCategories]=useState<PublicProductCategory[]>([]);
 const [rows,setRows]=useState<ProductCategoryRequest[]>([]);
 const [nextAfter,setNextAfter]=useState<number|null>(null);
 const lock=useRef(false);
 const load=useCallback(async()=>{
  const [cats,requests]=await Promise.all([access.client.publicProductCategories(),
   access.client.storeProductCategoryRequests(access.session,access.storeId)]);
  setCategories(cats);setRows(requests);
  setNextAfter(requests.length===100?requests[requests.length-1]!.id:null);
 },[access.client,access.session,access.storeId]);
 const refresh=useCallback(async()=>{
  if(lock.current)return;lock.current=true;setBusy(true);setMessage('');
  try{await load()}catch{setMessage('تعذر تحميل طلبات التصنيف. أعد المحاولة.')}
  finally{lock.current=false;setBusy(false)}
 },[load]);
 async function more(){
  if(lock.current||nextAfter===null)return;
  lock.current=true;setBusy(true);setMessage('');
  try{
   const page=await access.client.storeProductCategoryRequests(access.session,access.storeId,nextAfter);
   setRows(old=>[...old,...page.filter(r=>!old.some(x=>x.id===r.id))]);
   setNextAfter(page.length===100?page[page.length-1]!.id:null);
  }catch{setMessage('تعذر تحميل المزيد من الطلبات. أعد المحاولة.')}
  finally{lock.current=false;setBusy(false)}
 }
 useEffect(()=>{if(open&&access.active)void refresh()},[open,access.active,refresh]);
 async function submit(){
  if(lock.current||!slot||!access.active)return;
  let body=pending;
  if(!body){
   if(!name.trim()||!supportsMerchantRequestId())return;
   body={requestId:merchantRequestId(),nameAr:name.trim(),parentId:parent};
   try{slot.write(JSON.stringify(body));setPending(body)}catch{setMessage('تعذر حفظ مرجع الطلب.');return}
  }
  lock.current=true;setBusy(true);setMessage('');
  try{
   const row=await access.client.submitStoreProductCategoryRequest(access.session,access.storeId,body);
   slot.clear(body.requestId);setPending(null);setName('');setParent(null);
   setRows(old=>[...old.filter(r=>r.id!==row.id),row]);setMessage('أُرسل طلب التصنيف للمشغّل.');
  }catch(e){
   if(e instanceof ServiceError&&[400,409].includes(e.status)){slot.clear(body.requestId);setPending(null);setMessage('الاسم مستخدم أو أن التصنيف الأعلى غير متاح. راجع القائمة.')}
   else setMessage('لم تتأكد النتيجة. أعد تأكيد الطلب نفسه.');
  }finally{lock.current=false;setBusy(false)}
 }
 return <Stack gap="xs">
  <Button variant="ghost" expanded={open} onPress={()=>setOpen(v=>!v)}>طلب تصنيف غير موجود</Button>
  {open?<Stack gap="sm">
   {message?<Banner tone="info" role="status">{message}</Banner>:null}
   <Field label="اسم التصنيف المطلوب" value={name} onChangeText={setName} disabled={busy||!!pending} maxLength={120}/>
   <Body>التصنيف الأعلى</Body>
   <Button variant="secondary" selected={parent===null} disabled={busy||!!pending} onPress={()=>setParent(null)}>تصنيف رئيسي</Button>
   {productCategoryTree(categories).map(({category:c,path})=><Button key={c.id} variant="secondary" selected={parent===c.id}
    disabled={busy||!!pending} onPress={()=>setParent(c.id)}>{path}</Button>)}
   <Button disabled={busy||!slot||(!pending&&!name.trim())} onPress={()=>void submit()}>{pending?'إعادة تأكيد الطلب':'إرسال طلب التصنيف'}</Button>
   <Button variant="ghost" disabled={busy} onPress={()=>void refresh()}>تحديث الطلبات</Button>
   {rows.map(r=><Body key={r.id}>{r.nameAr} · {r.state==='pending'?'قيد المراجعة':r.state==='approved'?'معتمد':'مرفوض'}{r.note?' · '+r.note:''}</Body>)}
   {nextAfter!==null?<Button variant="ghost" disabled={busy} onPress={()=>void more()}>تحميل المزيد</Button>:null}
  </Stack>:null}
 </Stack>;
}
