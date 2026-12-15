import { colors } from '@bthwani/design-tokens';
import { useEffect, useState } from 'react';
import { uuid } from 'expo';
import { router, useLocalSearchParams } from 'expo-router';
import { Button, H4, Input, Paragraph, Spinner, XStack, YStack } from 'tamagui';
import { ServiceError, type Checkout, type Offer, type PublishedStore } from '@bthwani/api-client';
import type { Client, Commit } from '@bthwani/ui-expo/delivery-board';

type Props={api:Client;scope:string|undefined;busy:boolean;commit:Commit;pending:Attempt|undefined;setPending:(attempt:Attempt|undefined)=>void};
type Cart=Record<number,number>;
export type Attempt={scope:string;body:Checkout};
export function Market({api,scope,busy,commit,pending,setPending}:Props){
 const {shop}=useLocalSearchParams<{shop?:string}>();
 const [stores,setStores]=useState<PublishedStore[]>();
 const [detail,setDetail]=useState<{store:PublishedStore;offers:Offer[]}>();
 const [query,setQuery]=useState('');
 const [error,setError]=useState(false);
 const [refresh,setRefresh]=useState(0);
 const [cart,setCart]=useState<Cart>({});
 const retry=scope&&pending?.scope===scope?pending.body:undefined;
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
 function reserve(body:Checkout,reconcile=false){
  if(!scope)return;
  commit(async(client,session)=>{
   setPending({scope,body});
   // Reconcile a possibly committed attempt through a read before any replay.
   // A read failure retains the pending identity, including denial/conflict.
   const existing=reconcile?await client.checkoutReceipt(session,body):null;
   let saved=existing;
   if(!saved){
    try{saved=await client.checkout(session,body)}
    catch(e){
     if(e instanceof ServiceError&&[400,404,409].includes(e.status)){
      setPending(undefined);setRefresh(n=>n+1);
     }
     throw e;
    }
   }
   setPending(undefined);setCart({});router.replace('/');
   setRefresh(n=>n+1);
   return 'تم تسجيل الطلب رقم '+saved.id+' • راجع تفاصيله في طلباتي.';
  },'تغيّر العرض أو المخزون. راجع المنتجات والأسعار مجددًا.');
 }
 if(retry)return <YStack gap="2">
  <Paragraph text="right">راجع طلباتك أو استعلم عن نتيجة الحجز بنفس رقم المحاولة.</Paragraph>
  <Button disabled={busy} onPress={()=>reserve(retry,true)}>متابعة الحجز السابق</Button>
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
