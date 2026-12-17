import { useEffect, useState, type Dispatch, type SetStateAction } from 'react';
import { uuid } from 'expo';
import { router, useLocalSearchParams } from 'expo-router';
import { Button, ItemTitle, Body, Loading, Row, Stack } from '@bthwani/ui-expo/components';
import { ServiceError, type ActiveServiceArea, type ReviewedCheckout, type Offer, type PublishedStore } from '@bthwani/api-client';
import { draftQuantity,editLine,removeLine,reviewLine,reviewCart,adoptDraftOwner,visibleDrafts,updateDraft,type Cart,type CartDrafts } from './cart';
import { searchPublishedStores,type StoreFilters } from './store-search';
import { MarketplaceResults,StoreExperience } from './StoreExperience';
import type { Client, Commit } from '@bthwani/ui-expo/delivery-board';

type Props={api:Client;scope:string|undefined;busy:boolean;commit:Commit;pending:ReviewedCheckout|null;owner:string|undefined;canEditDraft:boolean;drafts:CartDrafts;setDrafts:Dispatch<SetStateAction<CartDrafts>>};
type StoreRead={api:Client;shop:string|undefined;refresh:number;data:PublishedStore[]|{store:PublishedStore;offers:Offer[]}|null};

export function Market({api,scope,busy,commit,pending,owner,canEditDraft,drafts,setDrafts}:Props){
 const {shop}=useLocalSearchParams<{shop?:string}>();
 const [read,setRead]=useState<StoreRead>();
 const [serviceAreas,setServiceAreas]=useState<ActiveServiceArea[]>([]);
 const [query,setQuery]=useState('');
 const [filters,setFilters]=useState<StoreFilters>({});
 const [refresh,setRefresh]=useState(0);
 const data=read?.shop===shop&&read?.api===api&&read.refresh===refresh?read.data:undefined;
 const stores=Array.isArray(data)?data:undefined;
 const detail=Array.isArray(data)?undefined:data;
 const error=data===null;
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
 const [blockedReview,setBlockedReview]=useState<{scope:string;requestId:string}>();
 const recoveryBlocked=blockedReview?.scope===scope&&blockedReview?.requestId===retry?.requestId;
 // biome-ignore lint/correctness/useExhaustiveDependencies: changing account or checkout revokes a previous close confirmation.
 useEffect(()=>setConfirmClose(false),[scope,retry?.requestId]);
 // A failed write temporarily clears verified order rows. Preserve the
 // in-memory recovery decision through that refresh, never across owners.
 // biome-ignore lint/correctness/useExhaustiveDependencies: the owner is the boundary of this in-memory recovery state.
 useEffect(()=>setBlockedReview(undefined),[owner]);
 useEffect(()=>{
  let active=true;
  setRead(undefined);
  function show(data:StoreRead['data']){
   if(active)setRead({api,shop,refresh,data});
  }
  async function load(){
   if(shop===undefined)return api.marketplace();
   if(typeof shop!=='string'||!/^[1-9][0-9]*$/.test(shop))throw new Error();
   return api.shop(Number(shop));
  }
  void load().then(show,()=>show(null));
  if(shop===undefined){
   void api.listActiveServiceAreas().then(areas=>{if(active)setServiceAreas(areas)},()=>{if(active)setServiceAreas([])});
  }
  return ()=>{active=false};
 },[api,shop,refresh]);
 function reserve(body:ReviewedCheckout,reconcile=false){
  if(!scope)return;
  commit(async(client,session)=>{
   // Persist before sending a reservation. No automatic write on restart.
   const reviewed=reconcile?body:await client.saveCheckoutAttempt(session,body);
   const existing=reconcile?await client.checkoutReceipt(session,reviewed):null;
   let saved=existing;
   if(!saved){
    try { saved=await client.checkout(session,reviewed); }
    catch(error){
     if(reconcile&&error instanceof ServiceError&&error.status===409){
      setBlockedReview({scope,requestId:reviewed.requestId});
     }
     throw error;
    }
   }
   // The order is authoritative. Failure to acknowledge attempt closure cannot
   // undo it or keep its submitted basket available for a new purchase.
   updateCart(body.storeId,()=>({}));router.setParams({shop:undefined});
   setRefresh(n=>n+1);
   const confirmed='تم تسجيل الطلب رقم '+saved.id+' • راجع تفاصيله في طلباتي.';
   try { await client.closeCheckoutAttempt(session,reviewed.requestId); }
   catch { return confirmed+' إذا بقيت المحاولة المحفوظة، استعلم عن نتيجتها قبل المتابعة.'; }
   return confirmed;
  },'تعذّر تأكيد الحجز. راجع المحاولة المحفوظة والعرض قبل المتابعة.');
 }
 if(retry)return <Stack gap="md" padding="lg" radius="card" background="surface">
  <ItemTitle align="right">محاولة شراء محفوظة</ItemTitle>
  <Body align="right">راجع المنتجات المحفوظة. سنستعلم عن النتيجة قبل إعادة الحجز.</Body>
  {retry.items.map(i=><Stack key={i.itemId} gap="xs">
   <Body align="right" emphasis="strong">{i.expected.title}</Body>
   <Body align="right">{i.quantity} {i.expected.unit} · {i.expected.priceMinor} {i.expected.currency}</Body>
  </Stack>)}
  <Body align="right">الإجمالي {retry.items.reduce((sum,i)=>sum+i.quantity*i.expected.priceMinor,0)} {retry.items[0]!.expected.currency}</Body>
  {retry.handoverMethod==='delivery'&&retry.deliveryDestination?<Body align="right">توصيل: {retry.deliveryDestination.recipientName} · {retry.deliveryDestination.address}</Body>:
   retry.handoverMethod==='pickup'?<Body align="right">طريقة التسليم: الاستلام من المتجر</Body>:null}
  {recoveryBlocked?<Body align="right" color="warning" role="alert">لا يمكن متابعة الحجز بهذه المراجعة. يمكنك إنهاء المحاولة ثم مراجعة طلب جديد.</Body>:
   <Button variant="primary" disabled={busy} onPress={()=>reserve(retry,true)}>متابعة الحجز السابق</Button>}
  {confirmClose?<Stack gap="sm">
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
 const matches=stores&&searchPublishedStores(stores,query,filters);
 const loading=data===undefined;
 return <Stack gap="lg">
  <Row gap="sm" flexWrap="wrap">
   {shop!==undefined?<Button variant="ghost" disabled={busy} onPress={()=>router.setParams({shop:undefined})}>كل المتاجر</Button>:null}
   <Button variant="ghost" disabled={busy||loading} onPress={()=>setRefresh(n=>n+1)}>
    {error?'إعادة المحاولة':shop===undefined?'تحديث المتاجر':'تحديث المتجر والعروض'}
   </Button>
  </Row>
  {error?<Stack background="warningSurface" radius="card" padding="lg" gap="sm">
    <Body color="warning" role="alert">{shop===undefined?'تعذّر عرض المتاجر.':'تعذّر عرض المتجر.'}</Body>
   </Stack>:
   shop===undefined&&matches?<MarketplaceResults stores={matches} serviceAreas={serviceAreas} carts={storesForScope} query={query} busy={busy}
    filters={filters} onFilters={setFilters} onQuery={setQuery} onOpen={id=>router.setParams({shop:String(id)})}/>:
   detail&&String(detail.store.id)===shop?<StoreExperience store={detail.store} offers={offers} cart={cart} review={review}
    busy={busy} locked={!draftReady} signedIn={!!scope} onChange={change}
    onEdit={(item,raw)=>updateCart(detail.store.id,prev=>editLine(prev,item,raw))}
    onReview={item=>updateCart(detail.store.id,prev=>reviewLine(prev,item))}
    onRemove={id=>updateCart(detail.store.id,prev=>removeLine(prev,id))}
    onClear={()=>updateCart(detail.store.id,()=>({}))}
    onCheckout={choice=>reserve({storeId:detail.store.id,requestId:uuid.v4(),items:review.items,...choice})}/>:<Loading/>}
 </Stack>;
}
