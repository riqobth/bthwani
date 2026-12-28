import {parseIntegerInput,ServiceError,type ReorderLocation,type ReorderLocations} from '@bthwani/api-client';
import {Banner,Body,Button,Field,Row,Stack} from '@bthwani/ui/components';
import {useEffect,useRef,useState} from 'react';
import type {GTINAccess} from '../../catalog/identity/GTINLookup';

export function ReorderSettings({access,itemId,focusStock}:{access:GTINAccess;itemId:number;focusStock?:string}){
 const {client,session,storeId,active}=access;
 const [open,setOpen]=useState(!!focusStock);
 const [page,setPage]=useState<ReorderLocations>();
 const [focused,setFocused]=useState<ReorderLocation>();
 const [selected,setSelected]=useState<string>();
 const [draft,setDraft]=useState('');
 const [busy,setBusy]=useState(false);
 const [failed,setFailed]=useState(false);
 const [message,setMessage]=useState('');
 const [revision,setRevision]=useState(0);
 const generation=useRef(0);
 const writing=useRef(false);
 function select(location:ReorderLocation){
  setSelected(location.stockId);setDraft(location.threshold?.toString()??'');setMessage('');
 }
 // biome-ignore lint/correctness/useExhaustiveDependencies: Revision explicitly retries the read.
 useEffect(()=>{
  const current=++generation.current;
  if(!open||!active)return;
  setBusy(true);setFailed(false);setPage(undefined);setFocused(undefined);setMessage('');
  void Promise.all([
   client.reorderLocations(session,storeId,itemId),
   focusStock?client.reorderThreshold(session,storeId,itemId,focusStock):Promise.resolve(undefined),
  ]).then(([locations,focus])=>{
   if(current!==generation.current)return;
   const initial=focus?.location??locations.central;
   setPage(locations);setFocused(focus?.location);setSelected(initial.stockId);setDraft(initial.threshold?.toString()??'');setMessage('');
  },()=>{
   if(current===generation.current)setFailed(true);
  }).finally(()=>{if(current===generation.current)setBusy(false)});
  return ()=>{generation.current++};
 },[open,active,client,session,storeId,itemId,focusStock,revision]);
 const locations=page?[page.central,...page.branches]:[];
 if(focused&&!locations.some(l=>l.stockId===focused.stockId))locations.push(focused);
 const location=locations.find(l=>l.stockId===selected);
 function replace(updated:ReorderLocation){
  setPage(p=>p?{...p,central:p.central.stockId===updated.stockId?updated:p.central,
   branches:p.branches.map(b=>b.stockId===updated.stockId?updated:b)}:p);
  setFocused(f=>f?.stockId===updated.stockId?updated:f);
  setDraft(updated.threshold?.toString()??'');
 }
 async function more(){
  if(!page?.next||busy||!active)return;
  const current=generation.current;setBusy(true);setMessage('');
  try{
   const next=await client.reorderLocations(session,storeId,itemId,page.next);
   if(current!==generation.current)return;
   setPage(p=>p?{...next,branches:[...p.branches,...next.branches.filter(b=>!p.branches.some(a=>a.stockId===b.stockId))]}:p);
  }catch{if(current===generation.current)setMessage('تعذّر تحميل المواقع التالية. أعد المحاولة.')}
  finally{if(current===generation.current)setBusy(false)}
 }
 async function save(threshold:number|null){
  if(!location||busy||writing.current||!active||location.threshold===threshold)return;
  const current=generation.current;writing.current=true;setBusy(true);setMessage('');
  try{
   const state=await client.setReorderThreshold(session,storeId,itemId,location.stockId,{
    revision:location.revision,unit:location.unit,threshold,
   });
   if(current===generation.current){replace(state.location);setMessage(threshold===null?'أُوقف تنبيه إعادة الطلب.':'حُفظ حد إعادة الطلب.')}
  }catch(error){
   if(current!==generation.current)return;
   try{
    const state=await client.reorderThreshold(session,storeId,itemId,location.stockId);
    if(current!==generation.current)return;
    replace(state.location);
    setMessage(error instanceof ServiceError&&error.status===409?
     'تغيّر الإعداد. راجع القيمة الحالية قبل الحفظ.':
     state.location.unit===location.unit&&state.location.threshold===threshold?
      'الإعداد الحالي يطابق القيمة المطلوبة.':'لم تتأكد نتيجة الحفظ. عُرض الإعداد الحالي للمراجعة.');
   }catch{
    if(current===generation.current){setPage(undefined);setFocused(undefined);setFailed(true);
     setMessage('لم تتأكد نتيجة الحفظ. أعد قراءة الإعداد قبل المتابعة.')}
   }
  }finally{writing.current=false;if(current===generation.current)setBusy(false)}
 }
 const value=parseIntegerInput(draft,1,2147483647);
 return <Stack gap="sm" testID={`reorder-settings-${itemId}`}>
  <Button variant="secondary" expanded={open} disabled={!active||busy} onPress={()=>setOpen(v=>!v)}>حد إعادة الطلب</Button>
  {open?<>
   <Body>فعّل تنبيه المتجر عند نزول الرصيد المتاح المسجل للموقع تحت الحد. يشمل الرصيد الدفعات المنتهية ولا ينشئ أمر شراء.</Body>
   {busy?<Body role="status">جارٍ التحقق من إعداد الموقع.</Body>:null}
   {message?<Banner tone="info" role="status">{message}</Banner>:null}
   {failed?<Button variant="secondary" disabled={busy} onPress={()=>setRevision(n=>n+1)}>إعادة قراءة الحد</Button>:null}
   {page?<>
    <Row gap="xs" flexWrap="wrap">
     {locations.map(l=><Button key={l.stockId} compact variant={selected===l.stockId?'tonal':'ghost'}
      selected={selected===l.stockId} disabled={busy} onPress={()=>select(l)}>{l.name}{l.enabled?'':' · متوقف'}</Button>)}
    </Row>
    {page.next?<Button variant="ghost" disabled={busy} onPress={()=>void more()}>عرض مواقع إضافية</Button>:null}
    {location?<>
     <Body emphasis="strong">{location.name} · المتاح {location.availableQty} {location.unit}</Body>
     <Body>{location.threshold===null?'التنبيه غير مفعّل':`حد التنبيه الحالي ${location.threshold} ${location.unit}`}</Body>
     <Field label={`حد التنبيه (${location.unit})`} value={draft} onChangeText={setDraft} keyboardType="numeric" disabled={busy}/>
     <Button disabled={busy||value===null||value===location.threshold} onPress={()=>{if(value!==null)void save(value)}}>حفظ حد إعادة الطلب</Button>
     {location.threshold!==null?<Button variant="ghost" disabled={busy} onPress={()=>void save(null)}>إيقاف تنبيه الموقع</Button>:null}
    </>:null}
   </>:null}
  </>:null}
 </Stack>
}
