import {useEffect,useRef,useState} from 'react';
import {ServiceError,type ComplementCandidate,type OfferComplements,type OfferComplementsInput} from '@bthwani/api-client';
import {Banner,Body,Button,Field,Stack,Row} from '@bthwani/ui/components';
import type {GTINAccess} from '../identity/GTINLookup';

export function OfferComplementEditor({access,itemId,blocked=false}:{access:GTINAccess;itemId:number;blocked?:boolean}){
 const {client,session,storeId}=access;
 const [open,setOpen]=useState(false);
 const [query,setQuery]=useState('');
 const [base,setBase]=useState<OfferComplements>();
 const [selected,setSelected]=useState<ComplementCandidate[]>([]);
 const [options,setOptions]=useState<ComplementCandidate[]>([]);
 const [more,setMore]=useState(false);
 const [attempt,setAttempt]=useState<OfferComplementsInput>();
 const [busy,setBusy]=useState(false);
 const [message,setMessage]=useState('');
 const running=useRef(false);
 function apply(value:OfferComplements){
  setBase(value);setSelected(value.selected);setOptions(value.candidates);setMore(value.candidates.length===50);
 }
 // biome-ignore lint/correctness/useExhaustiveDependencies: access is scoped to this keyed editor.
 useEffect(()=>{
  if(!open)return;
  let active=true;
  void client.offerComplements(session,storeId,itemId).then(v=>{if(active)apply(v)},()=>{if(active)setMessage('تعذر تحميل المنتجات المكملة.')});
  return ()=>{active=false};
 },[client,session,storeId,itemId,open]);
 const changed=JSON.stringify(selected.map(c=>c.id))!==JSON.stringify(base?.selected.map(c=>c.id));
 const locked=blocked||busy||!!attempt;
 async function reload(){
  if(running.current)return;
  running.current=true;setBusy(true);
  try{apply(await client.offerComplements(session,storeId,itemId));setAttempt(undefined);setMessage('تم تحديث المنتجات المكملة.')}
  catch{setMessage('تعذر التحقق من المنتجات المكملة.')}
  finally{running.current=false;setBusy(false)}
 }
 async function loadMore(){
  const last=options.at(-1);
  if(!last||running.current)return;
  running.current=true;setBusy(true);
  try{
   const next=await client.offerComplements(session,storeId,itemId,last.id);
   if(next.revision!==base?.revision){setMessage('تغير العرض. حدّث البيانات قبل المتابعة.');setMore(false);return}
   setOptions(old=>[...old,...next.candidates]);setMore(next.candidates.length===50);
  }catch{setMessage('تعذر تحميل المزيد من المنتجات.')}
  finally{running.current=false;setBusy(false)}
 }
 async function save(){
  if(!base||running.current||blocked||(!attempt&&!changed))return;
  const command=attempt??{revision:base.revision,items:selected.map(c=>c.id)};
  running.current=true;setBusy(true);setAttempt(command);setMessage('');
  try{apply(await client.setOfferComplements(session,storeId,itemId,command));setAttempt(undefined);setMessage('تم حفظ المنتجات المكملة.')}
  catch(error){
   if(error instanceof ServiceError&&[400,404,409].includes(error.status)){
    setAttempt(undefined);setMessage('لم يُقبل التعديل. تحقق من البيانات الحالية قبل إعادة التحرير.');
   }else setMessage('لم تتأكد نتيجة الحفظ. أعد تأكيد التعديل نفسه أو تحقق من النتيجة.');
  }finally{running.current=false;setBusy(false)}
 }
 function toggle(c:ComplementCandidate){
  if(locked)return;
  setSelected(old=>old.some(x=>x.id===c.id)?old.filter(x=>x.id!==c.id):
   old.length<6&&!old.some(x=>x.productId===c.productId)?[...old,c]:old);
 }
 return <Stack gap="xs" testID="offer-complement-editor">
  <Button variant="secondary" expanded={open} disabled={!!attempt||busy} onPress={()=>setOpen(v=>!v)}>المنتجات المكملة</Button>
  {open?<>
  <Body color="muted">اختر حتى ستة منتجات من المتجر. عند تركها فارغة تظهر اقتراحات من الكتالوج.</Body>
  {selected.map(c=><Row key={c.id} alignItems="center" gap="xs" flexWrap="wrap">
   <Body>{c.title}</Body><Button compact variant="ghost" disabled={locked} onPress={()=>toggle(c)}>إزالة</Button>
  </Row>)}
  <Field label="بحث في المنتجات المحملة" value={query} onChangeText={setQuery} disabled={locked}/>
  {options.filter(c=>c.title.includes(query.trim())&&!selected.some(x=>x.productId===c.productId)).map(c=><Button key={c.id} compact variant="secondary"
   disabled={locked||selected.length>=6} onPress={()=>toggle(c)}>{c.title} · إضافة</Button>)}
  {more?<Button compact variant="ghost" disabled={locked} onPress={()=>void loadMore()}>تحميل منتجات أخرى</Button>:null}
  {message?<Banner role="status" tone="info">{message}</Banner>:null}
  {base?<Button disabled={blocked||busy||(!attempt&&!changed)} onPress={()=>void save()}>{attempt?'إعادة تأكيد الحفظ':'حفظ المنتجات المكملة'}</Button>:null}
  <Button compact variant="ghost" disabled={blocked||busy} onPress={()=>void reload()}>التحقق من المنتجات المكملة الحالية</Button>
  </>:null}
 </Stack>;
}
