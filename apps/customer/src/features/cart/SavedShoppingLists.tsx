import {isDefiniteWriteRejection,type ProductClient,type SavedShoppingList,type Session,type ShoppingLists} from '@bthwani/api-client';
import {Body,Button,Field,ItemTitle,Row,Stack} from '@bthwani/ui/components';
import {uuid} from 'expo';
import {useEffect,useRef,useState} from 'react';
import {SharedShoppingList} from './SharedShoppingList';
import {ShoppingListShare} from './ShoppingListShare';
import {encodeSharedList,type SharedListLine} from './shared-list-code';
import type {SharedOffer} from './shared-list-cart';
import {appendCartItems,draftListValue,listDraft,listLineKey,listWriteOutcome,type ListDraft} from './saved-shopping-list';

type Group={storeId:number;rows:SharedOffer[]};

function useDraftLabels(api:ProductClient,items:ListDraft['items']){
 const key=items.map(listLineKey).join(',');
 const [labels,setLabels]=useState<{key:string;names:Record<string,string>}>({key:'',names:{}});
 useEffect(()=>{
  let active=true;
  const groups=new Map<number,number[]>();
  for(const part of key.split(',')){
   const [storeId,itemId]=part.split('.').map(Number);
   if(!storeId||!itemId)continue;
   const ids=groups.get(storeId)??[];ids.push(itemId);groups.set(storeId,ids);
  }
  void Promise.all(Array.from(groups,async ([storeId,ids])=>{
   try{
    const {offers}=await api.shop(storeId,true,ids);
    return offers.map(offer=>[listLineKey({storeId,itemId:offer.id}),offer.title] as const);
   }catch{return []}
  })).then(rows=>{if(active)setLabels({key,names:Object.fromEntries(rows.flat())})});
  return ()=>{active=false};
 },[api,key]);
 return labels.key===key?labels.names:{};
}

export function SavedShoppingLists({api,session,cartLines,disabled,cartDisabled,memoryOnly,onAdd,onLogin,onBack,onCart}:{
 api:ProductClient;session:Session|undefined;cartLines:readonly SharedListLine[];disabled:boolean;cartDisabled:boolean;memoryOnly:boolean;
 onAdd:(groups:Group[])=>boolean;onLogin:()=>void;onBack:()=>void;onCart:()=>void
}){
 const [attempt,setAttempt]=useState(0);
 const [read,setRead]=useState<{attempt:number;value:ShoppingLists}>();
 const document=read?.attempt===attempt?read.value:undefined;
 const [loadError,setLoadError]=useState(false);
 const [draft,setDraft]=useState<ListDraft>();
 const labels=useDraftLabels(api,draft?.items??[]);
 const [review,setReview]=useState<SavedShoppingList>();
 const [deleting,setDeleting]=useState<string>();
 const [pending,setPending]=useState<ShoppingLists>();
 const [conflict,setConflict]=useState(false);
 const [working,setWorking]=useState(false);
 const [message,setMessage]=useState('');
 const lock=useRef(false),alive=useRef(true);
 useEffect(()=>{alive.current=true;return ()=>{alive.current=false}},[]);
 useEffect(()=>{
  if(!session)return;
  let active=true;
  setLoadError(false);
  void api.shoppingLists(session).then(value=>{if(active)setRead({attempt,value})},()=>{
   if(active)setLoadError(true);
  });
  return ()=>{active=false};
 },[api,session,attempt]);
 const blocked=disabled||working||!!pending||conflict;
 function accepted(value:ShoppingLists){
  setRead({attempt,value});setPending(undefined);setDraft(undefined);setDeleting(undefined);
  setConflict(false);setMessage('تم حفظ قوائم التسوق.');
 }
 function reload(){
  if(lock.current||pending)return;
  setRead(undefined);setDraft(undefined);setDeleting(undefined);setConflict(false);setMessage('');
  setAttempt(n=>n+1);
 }
 async function check(value:ShoppingLists){
  if(!session)return;
  const current=await api.shoppingLists(session);
  if(!alive.current)return;
  switch(listWriteOutcome(value,current)){
   case 'saved':accepted(current);break;
   case 'retry':
    setPending(value);setMessage('لم يتأكد الحفظ بعد. أعد المحاولة بالبيانات نفسها.');break;
   case 'conflict':
    setPending(undefined);setConflict(true);
    setMessage('تغيرت القوائم في جلسة أخرى. حدّث القوائم قبل التعديل.');break;
  }
 }
 async function write(value:ShoppingLists){
  if(!session||lock.current||disabled)return;
  lock.current=true;setWorking(true);setPending(value);setMessage('');
  try{
   const result=await api.saveShoppingLists(session,value);
   if(alive.current)accepted(result);
  }catch(error){
   if(!alive.current)return;
   if(isDefiniteWriteRejection(error)&&error.status!==409){
    setPending(undefined);
    setMessage(error.status===400?'تعذر حفظ القائمة. تحقق من الأسماء والكميات وتوفر العروض الجديدة.':'تعذر حفظ القائمة. تحقق من تسجيل الدخول.');
   }else{
    try{await check(value)}catch{
     if(alive.current)setMessage('تعذر التحقق من الحفظ. تحقق من الحالة أو أعد المحاولة بالبيانات نفسها.');
    }
   }
  }finally{lock.current=false;if(alive.current)setWorking(false)}
 }
 async function verify(){
  if(!pending||lock.current||!session)return;
  lock.current=true;setWorking(true);
  try{await check(pending)}catch{if(alive.current)setMessage('تعذر التحقق من الحفظ. حاول مجددًا.')}
  finally{lock.current=false;if(alive.current)setWorking(false)}
 }
 function saveDraft(){
  if(!document||!draft||blocked)return;
  const list=draftListValue(draft);
  if(!list){setMessage('أدخل اسمًا صالحًا وكميات من 1 إلى 10000 لكل صنف.');return}
  const exists=document.lists.some(row=>row.id===list.id);
  void write({...document,lists:exists?document.lists.map(row=>row.id===list.id?list:row):[...document.lists,list]});
 }
 if(review){
  const encoded=encodeSharedList(review.items);
  if(encoded)return <SharedShoppingList value={encoded} api={api} disabled={disabled||cartDisabled} memoryOnly={memoryOnly}
   title={review.name} backLabel="العودة إلى قوائم التسوق" onAdd={onAdd} onBack={()=>setReview(undefined)} onCart={onCart}/>;
 }
 return <Stack gap="lg">
  <ItemTitle>قوائم التسوق</ItemTitle>
  <Body color="muted">احتفظ بالمنتجات والكميات للشراء لاحقًا. راجع العروض الحالية قبل الإضافة إلى سلالك.</Body>
  {!session?<Stack gap="sm" padding="lg" radius="card" background="surface">
   <Body>سجّل الدخول لحفظ قوائمك والوصول إليها من أجهزتك.</Body>
   <Button onPress={onLogin}>تسجيل الدخول</Button>
  </Stack>:<>
   {!document&&!loadError?<Body role="status">جارٍ تحميل قوائمك.</Body>:null}
   {loadError?<Button onPress={reload}>إعادة تحميل القوائم</Button>:null}
   {document&&!draft?<>
    {!document.lists.length?<Body color="muted">لا توجد قوائم محفوظة بعد.</Body>:null}
    {document.lists.map(list=><Stack key={list.id} gap="sm" padding="lg" radius="card" background="surface" borderWidth={1} borderColor="border">
     <ItemTitle>{list.name}</ItemTitle>
     <Body color="muted">{list.items.length} صنف</Body>
     <Button disabled={blocked} onPress={()=>setReview(list)}>مراجعة وإضافة للسلة</Button>
     <Row gap="sm" flexWrap="wrap">
      <Button variant="secondary" disabled={blocked} onPress={()=>{setMessage('');setDraft(listDraft(list))}}>تعديل</Button>
      <Button compact variant="secondary" disabled={blocked} onPress={()=>{setMessage('');setDeleting(list.id)}}>حذف</Button>
     </Row>
     {deleting===list.id?<Stack gap="sm">
      <Body>هل تريد حذف هذه القائمة؟</Body>
      <Button variant="danger" disabled={blocked} onPress={()=>void write({...document,lists:document.lists.filter(row=>row.id!==list.id)})}>تأكيد الحذف</Button>
      <Button disabled={blocked} onPress={()=>setDeleting(undefined)}>إلغاء</Button>
     </Stack>:null}
     <ShoppingListShare lines={list.items} disabled={blocked}/>
    </Stack>)}
    <Button disabled={blocked||cartDisabled||document.lists.length>=20||!encodeSharedList(cartLines)}
     onPress={()=>{setMessage('');setDeleting(undefined);setDraft(listDraft({id:uuid.v4(),name:'قائمتي',items:[...cartLines]}))}}>
     إنشاء قائمة من سلالي
    </Button>
    {!encodeSharedList(cartLines)?<Stack gap="sm">
     <Body color="muted">أضف منتجات إلى سلالك لإنشاء قائمة منها. تدعم القائمة 50 صنفًا من 10 متاجر.</Body>
     <Button compact variant="secondary" onPress={onCart}>فتح سلتي</Button>
    </Stack>:null}
   </>:null}
   {draft?<Stack gap="md" padding="lg" radius="card" background="surface">
    <Field label="اسم القائمة" value={draft.name} maxLength={80} disabled={blocked} onChangeText={name=>setDraft(current=>current?{...current,name}:current)}/>
    {draft.items.map(item=><Row key={listLineKey(item)} gap="sm" alignItems="center">
     <Stack flex={1} gap="xs">
      <Body emphasis="strong">{labels[listLineKey(item)]??`المتجر ${item.storeId} · العرض ${item.itemId}`}</Body>
      <Field label="الكمية" accessibilityLabel={`كمية ${labels[listLineKey(item)]??`العرض ${item.itemId}`}`} value={item.raw} keyboardType="number-pad" disabled={blocked}
       onChangeText={raw=>setDraft(current=>current?{...current,items:current.items.map(row=>listLineKey(row)===listLineKey(item)?{...row,raw}:row)}:current)}/>
     </Stack>
     <Button compact variant="secondary" disabled={blocked} onPress={()=>setDraft(current=>current?{...current,items:current.items.filter(row=>listLineKey(row)!==listLineKey(item))}:current)}>إزالة</Button>
    </Row>)}
    <Button variant="secondary" disabled={blocked||cartDisabled} onPress={()=>{
     const next=appendCartItems(draft,cartLines);
     if(next){setDraft(next);setMessage('أُضيفت الأصناف الجديدة من سلالك.')}
     else setMessage('لا توجد أصناف جديدة قابلة للإضافة ضمن حدود القائمة.');
    }}>إضافة أصناف من سلالي</Button>
    <Button disabled={blocked} onPress={saveDraft}>حفظ القائمة</Button>
    <Button compact variant="secondary" disabled={blocked} onPress={()=>{setDraft(undefined);setMessage('')}}>إلغاء التعديل</Button>
   </Stack>:null}
   {pending?<Stack gap="sm">
    <Button disabled={working||disabled} onPress={()=>void verify()}>التحقق من الحفظ</Button>
    <Button variant="secondary" disabled={working||disabled} onPress={()=>void write(pending)}>إعادة الحفظ نفسه</Button>
   </Stack>:null}
   {conflict?<Button onPress={reload}>تحديث القوائم وإلغاء التعديل</Button>:null}
  </>}
  {message?<Body role="status">{message}</Body>:null}
  <Button compact variant="secondary" disabled={working||!!pending} onPress={onBack}>رجوع</Button>
 </Stack>;
}
