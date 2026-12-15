import { useEffect, useState, type Dispatch, type SetStateAction } from 'react';
import { uuid } from 'expo';
import { router, useLocalSearchParams } from 'expo-router';
import { Button, ItemTitle, Field, Body, Loading, Row, Stack } from '@bthwani/ui-expo/components';
import { type ReviewedCheckout, type Offer, type PublishedStore } from '@bthwani/api-client';
import { draftQuantity,editLine,removeLine,reviewLine,reviewCart,adoptDraftOwner,visibleDrafts,updateDraft,type Cart,type CartDrafts } from './cart';
import type { Client, Commit } from '@bthwani/ui-expo/delivery-board';

type Props={api:Client;scope:string|undefined;busy:boolean;commit:Commit;pending:ReviewedCheckout|null;owner:string|undefined;canEditDraft:boolean;drafts:CartDrafts;setDrafts:Dispatch<SetStateAction<CartDrafts>>};

export function Market({api,scope,busy,commit,pending,owner,canEditDraft,drafts,setDrafts}:Props){
 const {shop}=useLocalSearchParams<{shop?:string}>();
 const [stores,setStores]=useState<PublishedStore[]>();
 const [detail,setDetail]=useState<{store:PublishedStore;offers:Offer[]}>();
 const [query,setQuery]=useState('');
 const [error,setError]=useState(false);
 const [refresh,setRefresh]=useState(0);
 const draftReady=canEditDraft&&drafts.owner===owner;
 const storesForScope=visibleDrafts(drafts,owner,draftReady);
 const storeId=detail?.store.id;
 const cart:Cart=storeId!==undefined&&String(storeId)===shop?storesForScope[storeId]??{}:{};
 // Keep the verified owner's in-memory draft across route and temporary read changes.
 // No read or edit while identity/data readiness is uncertain.
 useEffect(()=>setDrafts(prev=>adoptDraftOwner(prev,owner)),[owner,setDrafts]);
 function updateCart(id:number,update:(current:Cart)=>Cart){
  if(draftReady)setDrafts(prev=>updateDraft(prev,owner,id,update));
 }
 const retry=scope?pending:null;
 const [confirmClose,setConfirmClose]=useState(false);
 useEffect(()=>setConfirmClose(false),[scope,retry?.requestId]);
 useEffect(()=>{
  let active=true;
  setDetail(undefined);setStores(undefined);setError(false);
  async function read(){
   if(shop===undefined){
    const list=await api.marketplace();
    if(active)setStores(list);
   }else{
    if(typeof shop!=='string'||!/^[1-9][0-9]*$/.test(shop))throw new Error();
    const result=await api.shop(Number(shop));
    if(active)setDetail(result);
   }
  }
  void read().catch(()=>{if(active)setError(true)});
  return ()=>{active=false};
 },[api,shop,refresh]);
 function reserve(body:ReviewedCheckout,reconcile=false){
  if(!scope)return;
  commit(async(client,session)=>{
   // Persist before sending a reservation. No automatic write on restart.
   const reviewed=reconcile?body:await client.saveCheckoutAttempt(session,body);
   const existing=reconcile?await client.checkoutReceipt(session,reviewed):null;
   const saved=existing??await client.checkout(session,reviewed);
   // Closing only after authoritative success preserves unknown outcomes.
   await client.closeCheckoutAttempt(session,reviewed.requestId);
   updateCart(body.storeId,()=>({}));router.setParams({shop:undefined});
   setRefresh(n=>n+1);
   return 'تم تسجيل الطلب رقم '+saved.id+' • راجع تفاصيله في طلباتي.';
  },'تعذّر تأكيد الحجز. راجع المحاولة المحفوظة والعرض قبل المتابعة.');
 }
 if(retry)return <Stack gap="3" padding="4" radius={18} background="surface">
  <ItemTitle align="right">محاولة شراء محفوظة</ItemTitle>
  <Body align="right">راجع المنتجات المحفوظة. سنستعلم عن النتيجة قبل إعادة الحجز.</Body>
  {retry.items.map(i=><Stack key={i.itemId} gap="1">
   <Body align="right" fontWeight="700">{i.expected.title}</Body>
   <Body align="right">{i.quantity} {i.expected.unit} · {i.expected.priceMinor} {i.expected.currency}</Body>
  </Stack>)}
  <Body align="right">الإجمالي {retry.items.reduce((sum,i)=>sum+i.quantity*i.expected.priceMinor,0)} {retry.items[0]!.expected.currency}</Body>
  <Button background="action" color="onAction" disabled={busy} onPress={()=>reserve(retry,true)}>متابعة الحجز السابق</Button>
  {confirmClose?<Stack gap="2">
   <Body align="right">إنهاء المحاولة يمنع إنشاء طلب جديد منها، ولا يلغي أي طلب مسجل.</Body>
   <Button disabled={busy} onPress={()=>commit(async(client,session)=>{
    await client.closeCheckoutAttempt(session,retry.requestId);
    setConfirmClose(false);updateCart(retry.storeId,()=>({}));setRefresh(n=>n+1);router.setParams({shop:undefined});
    return 'تم إنهاء المحاولة. راجع طلباتك.';
   },'لم يتأكد إنهاء المحاولة. راجع الحالة المحدّثة.')}>تأكيد إنهاء المحاولة</Button>
   <Button disabled={busy} onPress={()=>setConfirmClose(false)}>رجوع</Button>
  </Stack>:<Button disabled={busy} onPress={()=>setConfirmClose(true)}>إنهاء المحاولة السابقة</Button>}
 </Stack>;
 const offers=detail?.offers??[];
 const review=reviewCart(cart,offers);
 function change(item:Offer,delta:number){
  if(storeId===undefined)return;
  updateCart(storeId,prev=>{
   const qty=prev[item.id]?draftQuantity(prev[item.id]!):0;
   if(qty===null)return prev;
   const next=qty+delta;
   if(next<0||next>10000||(delta>0&&next>item.stockQty))return prev;
   return editLine(prev,item,String(next));
  });
 }
 const matches=stores?.filter(s=>[s.name,s.city,s.activity].some(v=>v.toLowerCase().includes(query.trim().toLowerCase())));
 return <Stack gap="3">
  {shop!==undefined?<Button disabled={busy} onPress={()=>router.setParams({shop:undefined})}>كل المتاجر</Button>:null}
  {error?<Button onPress={()=>setRefresh(n=>n+1)}>تعذّر عرض المتجر • إعادة المحاولة</Button>:
   shop===undefined&&matches?<>
    <Field aria-label="البحث في المتاجر" placeholder="ابحث بالاسم أو المدينة أو النشاط" align="right" value={query} onChangeText={setQuery}/>
    {!matches.length?<Body align="right">لا توجد متاجر مطابقة.</Body>:null}
    {matches.map(store=><Stack key={store.id} padding="4" radius={18} background="surface" gap="2">
     <ItemTitle align="right">{store.name}</ItemTitle>
     <Body align="right">{store.city} · {store.activity}</Body>
     {Object.keys(storesForScope[store.id]??{}).length?<Body align="right">سلة محفوظة أثناء التصفح: {Object.keys(storesForScope[store.id]??{}).length} أصناف</Body>:null}
     <Button background="action" color="onAction" disabled={busy} onPress={()=>router.setParams({shop:String(store.id)})}>تصفّح المتجر</Button>
    </Stack>)}
   </>:detail&&String(detail.store.id)===shop?<>
    <ItemTitle align="right">{detail.store.name}</ItemTitle>
    <Body align="right">{detail.store.city} · {detail.store.address}</Body>
    {!offers.length?<Body align="right">لا توجد منتجات متاحة حاليًا.</Body>:null}
    {offers.map(i=>{
     const line=cart[i.id];
     const qty=line?draftQuantity(line):0;
     const issue=review.errors[i.id];
     const max=Math.min(i.stockQty,10000);
     return <Stack key={i.id} testID={'market-offer-'+i.id} padding="4" radius={18} background="surface" gap="2">
      <ItemTitle align="right">{i.title}</ItemTitle>
      <Body align="right">{i.priceMinor} {i.currency} / {i.unit} · المتاح {i.stockQty}</Body>
      <Row alignItems="center" gap="3">
       <Button aria-label={'إضافة '+i.title} disabled={busy||!draftReady||qty===null||qty>=max||(!line&&review.lines.length>=50)||issue==='changed'} onPress={()=>change(i,1)}>+</Button>
       <Field aria-label={'كمية '+i.title} align="center" direction="ltr" keyboardType="numeric" flex={1} minWidth={60} value={line?.raw??'0'} disabled={busy||!draftReady||issue==='changed'||(!line&&review.lines.length>=50)} onChangeText={raw=>{if(storeId!==undefined)updateCart(storeId,prev=>editLine(prev,i,raw))}}/>
       <Button aria-label={'إنقاص '+i.title} disabled={busy||!draftReady||qty===null||qty===0||issue==='changed'} onPress={()=>change(i,-1)}>−</Button>
      </Row>
      {issue==='quantity'?<Body role="alert" align="right">أدخل عددًا صحيحًا من 1 إلى {max}، أو صفرًا لإزالة الصنف.</Body>:null}
      {issue==='changed'?<Stack gap="1">
       <Body role="alert" align="right">تغير العرض. السابق: {line!.expected.title} · {line!.expected.priceMinor} {line!.expected.currency} / {line!.expected.unit}. راجع بيانات العرض أعلاه.</Body>
       <Button disabled={busy} onPress={()=>updateCart(i.storeId,prev=>reviewLine(prev,i))}>اعتماد العرض الحالي — {i.title}</Button>
      </Stack>:null}
      {line?<Button disabled={busy} onPress={()=>updateCart(i.storeId,prev=>removeLine(prev,i.id))}>إزالة {i.title} من السلة</Button>:null}
     </Stack>;
    })}
    {review.lines.length?<Stack padding="4" radius={18} background="tint" gap="2">
     <ItemTitle align="right">سلة المتجر</ItemTitle>
     {review.lines.map(line=><Stack key={line.itemId} gap="1">
      <Body align="right">{line.expected.title} × {line.raw} {line.expected.unit}</Body>
      {review.errors[line.itemId]==='missing'?<>
       <Body role="alert" align="right">هذا العرض غير متاح الآن.</Body>
       <Button disabled={busy} onPress={()=>updateCart(detail.store.id,prev=>removeLine(prev,line.itemId))}>إزالة العرض غير المتاح</Button>
      </>:null}
     </Stack>)}
     {review.mixed?<Body role="alert" align="right">اختر عروضًا بعملة واحدة في الطلب.</Body>:null}
     {review.tooMany?<Body role="alert" align="right">لا يمكن أن يتجاوز الطلب 50 صنفًا.</Body>:null}
     {review.overflow?<Body role="alert" align="right">خفّض الكمية لتقليل الإجمالي.</Body>:null}
     <Body align="right">{review.valid?'الإجمالي '+review.total+' '+review.currency:'راجع كميات السلة والعروض قبل التأكيد.'}</Body>
     {review.valid&&review.total===0?<Body align="right">هذا الطلب لا يتطلب دفعًا. الاستلام من المتجر.</Body>:<Body align="right">تأكيد الطلب يحجز المنتجات. الدفع من المحفظة خطوة منفصلة.</Body>}
     <Button disabled={busy} onPress={()=>updateCart(detail.store.id,()=>({}))}>إفراغ سلة هذا المتجر</Button>
     {scope?<Button disabled={busy||!review.valid} background="action" color="onAction"
      onPress={()=>reserve({storeId:detail.store.id,requestId:uuid.v4(),items:review.items})}>تأكيد الطلب</Button>:<Body align="right">سجّل الدخول لإتمام الطلب.</Body>}
    </Stack>:null}
   </>:<Loading/>}
 </Stack>;
}
