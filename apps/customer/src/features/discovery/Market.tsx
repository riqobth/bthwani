import { colors } from '@bthwani/design-tokens';
import { useEffect, useState } from 'react';
import { uuid } from 'expo';
import { router, useLocalSearchParams } from 'expo-router';
import { Button, H4, Input, Paragraph, Spinner, XStack, YStack } from 'tamagui';
import { type ReviewedCheckout, type Offer, type PublishedStore } from '@bthwani/api-client';
import type { Client, Commit } from '@bthwani/ui-expo/delivery-board';

type Props={api:Client;scope:string|undefined;busy:boolean;commit:Commit;pending:ReviewedCheckout|null};
type Cart=Record<number,number>;
export function Market({api,scope,busy,commit,pending}:Props){
 const {shop}=useLocalSearchParams<{shop?:string}>();
 const [stores,setStores]=useState<PublishedStore[]>();
 const [detail,setDetail]=useState<{store:PublishedStore;offers:Offer[]}>();
 const [query,setQuery]=useState('');
 const [error,setError]=useState(false);
 const [refresh,setRefresh]=useState(0);
 const [cart,setCart]=useState<Cart>({});
 const retry=scope?pending:null;
 const [confirmClose,setConfirmClose]=useState(false);
 useEffect(()=>setConfirmClose(false),[scope,retry?.requestId]);
 useEffect(()=>{
  let active=true;
  setDetail(undefined);setStores(undefined);setError(false);setCart({});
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
   setCart({});router.replace('/');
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
    setConfirmClose(false);setCart({});setRefresh(n=>n+1);router.replace('/');
    return 'تم إنهاء المحاولة. راجع طلباتك.';
   },'لم يتأكد إنهاء المحاولة. راجع الحالة المحدّثة.')}>تأكيد إنهاء المحاولة</Button>
   <Button disabled={busy} onPress={()=>setConfirmClose(false)}>رجوع</Button>
  </YStack>:<Button disabled={busy} onPress={()=>setConfirmClose(true)}>إنهاء المحاولة السابقة</Button>}
 </YStack>;
 const offers=detail?.offers??[];
 const selected=offers.filter(i=>cart[i.id]);
 const currency=selected[0]?.currency;
 const total=selected.reduce((sum,i)=>sum+i.priceMinor*(cart[i.id]??0),0);
 function change(item:Offer,delta:number){
  setCart(prev=>({...prev,[item.id]:Math.max(0,Math.min(item.stockQty,10000,(prev[item.id]??0)+delta))}));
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
     <Button bg={colors.actionPrimary} color={colors.textOnAction} disabled={busy} onPress={()=>router.setParams({shop:String(store.id)})}>تصفّح المتجر</Button>
    </YStack>)}
   </>:detail&&String(detail.store.id)===shop?<>
    <H4 text="right">{detail.store.name}</H4>
    <Paragraph text="right">{detail.store.city} · {detail.store.address}</Paragraph>
    {!offers.length?<Paragraph text="right">لا توجد منتجات متاحة حاليًا.</Paragraph>:null}
    {offers.map(i=>{
     const qty=cart[i.id]??0;
     return <YStack key={i.id} testID={'market-offer-'+i.id} p="4" rounded={18} bg={colors.surfaceRaised} gap="2">
      <H4 text="right">{i.title}</H4>
      <Paragraph text="right">{i.priceMinor} {i.currency} / {i.unit} · المتاح {i.stockQty}</Paragraph>
      <XStack items="center" gap="3">
       <Button aria-label={'إضافة '+i.title} disabled={busy||qty>=Math.min(10000,i.stockQty)||(!qty&&selected.length>=50)||!!currency&&currency!==i.currency} onPress={()=>change(i,1)}>+</Button>
       <Paragraph>{qty}</Paragraph>
       <Button aria-label={'إنقاص '+i.title} disabled={busy||!qty} onPress={()=>change(i,-1)}>−</Button>
      </XStack>
     </YStack>;
    })}
    {selected.length?<YStack p="4" rounded={18} bg={colors.surfaceTint} gap="2">
     <H4 text="right">سلة المتجر</H4>
     {selected.map(i=><Paragraph key={i.id} text="right">{i.title} × {cart[i.id]} {i.unit}</Paragraph>)}
     <Paragraph text="right">{Number.isSafeInteger(total)?'الإجمالي '+total+' '+currency:'خفّض الكمية لتقليل الإجمالي'}</Paragraph>
     {total===0?<Paragraph text="right">هذا الطلب لا يتطلب دفعًا. الاستلام من المتجر.</Paragraph>:<Paragraph text="right">تأكيد الطلب يحجز المنتجات. الدفع من المحفظة خطوة منفصلة.</Paragraph>}
     {scope?<Button disabled={busy||!Number.isSafeInteger(total)} bg={colors.actionPrimary} color={colors.textOnAction}
      onPress={()=>reserve({storeId:detail.store.id,requestId:uuid.v4(),items:selected.map(({id,title,unit,priceMinor,currency})=>({
       itemId:id,quantity:cart[id]!,expected:{title,unit,priceMinor,currency}
      }))})}>تأكيد الطلب</Button>:<Paragraph text="right">سجّل الدخول لإتمام الطلب.</Paragraph>}
    </YStack>:null}
   </>:<Spinner/>}
 </YStack>;
}
