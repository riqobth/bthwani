import { colors } from '@bthwani/design-tokens';
import { useEffect, useState } from 'react';
import { uuid } from 'expo';
import { router, useLocalSearchParams } from 'expo-router';
import { Button, H4, Input, Paragraph, Spinner, XStack, YStack } from 'tamagui';
import { type ReviewedCheckout, type Offer, type PublishedStore } from '@bthwani/api-client';
import { draftQuantity,editLine,removeLine,reviewLine,reviewCart,type Cart,type StoreCarts } from './cart';
import type { Client, Commit } from '@bthwani/ui-expo/delivery-board';

type Props={api:Client;scope:string|undefined;busy:boolean;commit:Commit;pending:ReviewedCheckout|null};

export function Market({api,scope,busy,commit,pending}:Props){
 const {shop}=useLocalSearchParams<{shop?:string}>();
 const [stores,setStores]=useState<PublishedStore[]>();
 const [detail,setDetail]=useState<{store:PublishedStore;offers:Offer[]}>();
 const [query,setQuery]=useState('');
 const [error,setError]=useState(false);
 const [refresh,setRefresh]=useState(0);
 const [drafts,setDrafts]=useState<{owner:string|undefined;stores:StoreCarts}>({owner:scope,stores:{}});
 const storesForScope=drafts.owner===scope?drafts.stores:{};
 const storeId=detail?.store.id;
 const cart:Cart=storeId!==undefined&&String(storeId)===shop?storesForScope[storeId]??{}:{};
 // A changed/unknown account never reads a previous account's draft.
 useEffect(()=>setDrafts(prev=>prev.owner===scope?prev:{owner:scope,stores:{}}),[scope]);
 function updateCart(id:number,update:(current:Cart)=>Cart){
  setDrafts(prev=>{
   if(prev.owner!==scope)return prev;
   return {owner:scope,stores:{...prev.stores,[id]:update(prev.stores[id]??{})}};
  });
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
   updateCart(body.storeId,()=>({}));router.replace('/');
   setRefresh(n=>n+1);
   return 'تم تسجيل الطلب رقم '+saved.id+' • راجع تفاصيله في طلباتي.';
  },'تعذّر تأكيد الحجز. راجع المحاولة المحفوظة والعرض قبل المتابعة.');
 }
 if(retry)return <YStack gap="3" p="4" rounded={18} bg={colors.surfaceRaised}>
  <H4 text="right">محاولة شراء محفوظة</H4>
  <Paragraph text="right">راجع المنتجات المحفوظة. سنستعلم عن النتيجة قبل إعادة الحجز.</Paragraph>
  {retry.items.map(i=><YStack key={i.itemId} gap="1">
   <Paragraph text="right" fontWeight="700">{i.expected.title}</Paragraph>
   <Paragraph text="right">{i.quantity} {i.expected.unit} · {i.expected.priceMinor} {i.expected.currency}</Paragraph>
  </YStack>)}
  <Paragraph text="right">الإجمالي {retry.items.reduce((sum,i)=>sum+i.quantity*i.expected.priceMinor,0)} {retry.items[0]!.expected.currency}</Paragraph>
  <Button bg={colors.actionPrimary} color={colors.textOnAction} disabled={busy} onPress={()=>reserve(retry,true)}>متابعة الحجز السابق</Button>
  {confirmClose?<YStack gap="2">
   <Paragraph text="right">إنهاء المحاولة يمنع إنشاء طلب جديد منها، ولا يلغي أي طلب مسجل.</Paragraph>
   <Button disabled={busy} onPress={()=>commit(async(client,session)=>{
    await client.closeCheckoutAttempt(session,retry.requestId);
    setConfirmClose(false);updateCart(retry.storeId,()=>({}));setRefresh(n=>n+1);router.replace('/');
    return 'تم إنهاء المحاولة. راجع طلباتك.';
   },'لم يتأكد إنهاء المحاولة. راجع الحالة المحدّثة.')}>تأكيد إنهاء المحاولة</Button>
   <Button disabled={busy} onPress={()=>setConfirmClose(false)}>رجوع</Button>
  </YStack>:<Button disabled={busy} onPress={()=>setConfirmClose(true)}>إنهاء المحاولة السابقة</Button>}
 </YStack>;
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
 return <YStack gap="3">
  {shop!==undefined?<Button disabled={busy} onPress={()=>router.replace('/')}>كل المتاجر</Button>:null}
  {error?<Button onPress={()=>setRefresh(n=>n+1)}>تعذّر عرض المتجر • إعادة المحاولة</Button>:
   shop===undefined&&matches?<>
    <Input aria-label="البحث في المتاجر" placeholder="ابحث بالاسم أو المدينة أو النشاط" text="right" value={query} onChangeText={setQuery}/>
    {!matches.length?<Paragraph text="right">لا توجد متاجر مطابقة.</Paragraph>:null}
    {matches.map(store=><YStack key={store.id} p="4" rounded={18} bg={colors.surfaceRaised} gap="2">
     <H4 text="right">{store.name}</H4>
     <Paragraph text="right">{store.city} · {store.activity}</Paragraph>
     {Object.keys(storesForScope[store.id]??{}).length?<Paragraph text="right">سلة محفوظة أثناء التصفح: {Object.keys(storesForScope[store.id]??{}).length} أصناف</Paragraph>:null}
     <Button bg={colors.actionPrimary} color={colors.textOnAction} disabled={busy} onPress={()=>router.setParams({shop:String(store.id)})}>تصفّح المتجر</Button>
    </YStack>)}
   </>:detail&&String(detail.store.id)===shop?<>
    <H4 text="right">{detail.store.name}</H4>
    <Paragraph text="right">{detail.store.city} · {detail.store.address}</Paragraph>
    {!offers.length?<Paragraph text="right">لا توجد منتجات متاحة حاليًا.</Paragraph>:null}
    {offers.map(i=>{
     const line=cart[i.id];
     const qty=line?draftQuantity(line):0;
     const issue=review.errors[i.id];
     const max=Math.min(i.stockQty,10000);
     return <YStack key={i.id} testID={'market-offer-'+i.id} p="4" rounded={18} bg={colors.surfaceRaised} gap="2">
      <H4 text="right">{i.title}</H4>
      <Paragraph text="right">{i.priceMinor} {i.currency} / {i.unit} · المتاح {i.stockQty}</Paragraph>
      <XStack items="center" gap="3">
       <Button aria-label={'إضافة '+i.title} disabled={busy||qty===null||qty>=max||(!line&&review.lines.length>=50)||issue==='changed'} onPress={()=>change(i,1)}>+</Button>
       <Input aria-label={'كمية '+i.title} text="center" direction="ltr" keyboardType="numeric" flex={1} minW={60} value={line?.raw??'0'} disabled={busy||issue==='changed'||(!line&&review.lines.length>=50)} onChangeText={raw=>{if(storeId!==undefined)updateCart(storeId,prev=>editLine(prev,i,raw))}}/>
       <Button aria-label={'إنقاص '+i.title} disabled={busy||qty===null||qty===0||issue==='changed'} onPress={()=>change(i,-1)}>−</Button>
      </XStack>
      {issue==='quantity'?<Paragraph role="alert" text="right">أدخل عددًا صحيحًا من 1 إلى {max}، أو صفرًا لإزالة الصنف.</Paragraph>:null}
      {issue==='changed'?<YStack gap="1">
       <Paragraph role="alert" text="right">تغير العرض. السابق: {line!.expected.title} · {line!.expected.priceMinor} {line!.expected.currency} / {line!.expected.unit}. راجع بيانات العرض أعلاه.</Paragraph>
       <Button disabled={busy} onPress={()=>updateCart(i.storeId,prev=>reviewLine(prev,i))}>اعتماد العرض الحالي — {i.title}</Button>
      </YStack>:null}
      {line?<Button disabled={busy} onPress={()=>updateCart(i.storeId,prev=>removeLine(prev,i.id))}>إزالة {i.title} من السلة</Button>:null}
     </YStack>;
    })}
    {review.lines.length?<YStack p="4" rounded={18} bg={colors.surfaceTint} gap="2">
     <H4 text="right">سلة المتجر</H4>
     {review.lines.map(line=><YStack key={line.itemId} gap="1">
      <Paragraph text="right">{line.expected.title} × {line.raw} {line.expected.unit}</Paragraph>
      {review.errors[line.itemId]==='missing'?<>
       <Paragraph role="alert" text="right">هذا العرض غير متاح الآن.</Paragraph>
       <Button disabled={busy} onPress={()=>updateCart(detail.store.id,prev=>removeLine(prev,line.itemId))}>إزالة العرض غير المتاح</Button>
      </>:null}
     </YStack>)}
     {review.mixed?<Paragraph role="alert" text="right">اختر عروضًا بعملة واحدة في الطلب.</Paragraph>:null}
     {review.tooMany?<Paragraph role="alert" text="right">لا يمكن أن يتجاوز الطلب 50 صنفًا.</Paragraph>:null}
     {review.overflow?<Paragraph role="alert" text="right">خفّض الكمية لتقليل الإجمالي.</Paragraph>:null}
     <Paragraph text="right">{review.valid?'الإجمالي '+review.total+' '+review.currency:'راجع كميات السلة والعروض قبل التأكيد.'}</Paragraph>
     {review.valid&&review.total===0?<Paragraph text="right">هذا الطلب لا يتطلب دفعًا. الاستلام من المتجر.</Paragraph>:<Paragraph text="right">تأكيد الطلب يحجز المنتجات. الدفع من المحفظة خطوة منفصلة.</Paragraph>}
     <Button disabled={busy} onPress={()=>updateCart(detail.store.id,()=>({}))}>إفراغ سلة هذا المتجر</Button>
     {scope?<Button disabled={busy||!review.valid} bg={colors.actionPrimary} color={colors.textOnAction}
      onPress={()=>reserve({storeId:detail.store.id,requestId:uuid.v4(),items:review.items})}>تأكيد الطلب</Button>:<Paragraph text="right">سجّل الدخول لإتمام الطلب.</Paragraph>}
    </YStack>:null}
   </>:<Spinner/>}
 </YStack>;
}
