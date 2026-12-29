import {useEffect,useState,type ReactNode} from 'react';
import {formatMoney,type Offer,type PublishedStore,type Session,type productClient} from '@bthwani/api-client';
import {Body,Button,Field,Row,SectionTitle,Stack} from '@bthwani/ui/components';
import {StorefrontIdentity} from '@bthwani/ui/storefront-header';
import {StoreShare} from '@bthwani/ui/store-share';
import {StoreInquiry} from '@bthwani/ui/store-inquiry';
import {router} from 'expo-router';
import {StoreBusinessContact} from './StoreBusinessContact';
import type {PublishedBusinessContact} from './useStoreBusinessContact';
import {StoreInformationPages} from './StoreInformationPages';

export function ContactOnlyStore({api,session,store,contact,offers,complete,onNextPage,onBack,backLabel,onRefresh,initialInquiryOpen,sharedId,initialQuery,cartPanel}:{
 api:ReturnType<typeof productClient>;session?:Session;store:PublishedStore;contact:PublishedBusinessContact;
 offers:Offer[];complete:boolean;onNextPage:()=>Promise<boolean>;onBack:()=>void;backLabel:string;
 onRefresh:()=>void;initialInquiryOpen?:boolean;sharedId?:number;initialQuery?:string;cartPanel?:ReactNode;
}){
 const [query,setQuery]=useState(initialQuery??'');
 const [search,setSearch]=useState<{query:string;rows:Offer[]}|null>(null);
 const [failed,setFailed]=useState(false);
 const [retry,setRetry]=useState(0);
 const [selected,setSelected]=useState<Offer|null>(null);
 const [lookupFailed,setLookupFailed]=useState(false);
 const [paging,setPaging]=useState(false);
 const [pageFailed,setPageFailed]=useState(false);
 const term=query.trim();
 // biome-ignore lint/correctness/useExhaustiveDependencies: retry repeats a failed search.
 useEffect(()=>{
  if(!term)return;
  let live=true;
  const timer=setTimeout(()=>{
   void api.searchStoreOffers(store.id,term).then(rows=>{
    if(live){setSearch({query:term,rows});setFailed(false)}
   },()=>{if(live)setFailed(true)});
  },250);
  return ()=>{live=false;clearTimeout(timer)};
 },[api,store.id,term,retry]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: retry repeats a failed shared-product lookup.
 useEffect(()=>{
  if(sharedId===undefined)return;
  let live=true;
  void api.catalogueLookup(store.id,[sharedId]).then(rows=>{
   if(live){setSelected(rows.find(row=>row.id===sharedId)??null);setLookupFailed(!rows.length)}
  },()=>{if(live)setLookupFailed(true)});
  return ()=>{live=false};
 },[api,store.id,sharedId,retry]);
 const rows=term?(search?.query===term?search.rows:undefined):offers;
 async function next(){
  if(paging)return;
  setPaging(true);setPageFailed(false);
  try{if(!await onNextPage())setPageFailed(true)}
  catch{setPageFailed(true)}
  finally{setPaging(false)}
 }
 return <Stack gap="lg">
  <Row gap="sm" alignItems="center" flexWrap="wrap">
   <Button variant="secondary" onPress={onBack}>{backLabel}</Button>
   <StoreShare storeId={store.id}/>
   <Button variant="ghost" onPress={onRefresh}>تحديث المتجر</Button>
  </Row>
  <Stack background="surface" radius="card" padding="lg" gap="sm">
   <StorefrontIdentity pageTitle name={store.name} subtitle={`${store.activity} · ${store.city}`} shopping/>
   {store.address?<Body color="muted">{store.address}</Body>:null}
   <StoreBusinessContact contact={contact} api={api} session={session} storeId={store.id} initialInquiryOpen={initialInquiryOpen}/>
  </Stack>
  {cartPanel?<Stack background="surface" radius="card" padding="lg" gap="sm">
   <Body role="status" color="warning">هذا المتجر متاح للتواصل فقط. لا يمكن تأكيد الطلب من السلة.</Body>
   {cartPanel}
  </Stack>:null}
  <StoreInformationPages api={api} storeId={store.id}/>
  <Stack gap="md">
   <SectionTitle>كتالوج المتجر</SectionTitle>
   <Field aria-label="البحث في منتجات المتجر" value={query} maxLength={120} placeholder="ابحث عن منتج"
    onChangeText={value=>{setQuery(value);setFailed(false);setSelected(null)}}/>
   {selected?<Stack background="surface" radius="card" padding="md" gap="sm">
    <Body emphasis="strong">{selected.title}</Body>
    <Body color="muted">{selected.unit} · {formatMoney(selected.priceMinor,selected.currency)}</Body>
    <StoreInquiry client={api} session={session} storeId={store.id} itemId={selected.id} itemTitle={selected.title}
     onSignIn={()=>router.push({pathname:'/',params:{account:'1'}})}/>
    <Button variant="ghost" onPress={()=>setSelected(null)}>إغلاق تفاصيل المنتج</Button>
   </Stack>:null}
   {failed||lookupFailed?<Stack gap="xs">
    <Body role="alert" color="warning">تعذّر تحميل بعض منتجات المتجر.</Body>
    <Button variant="secondary" onPress={()=>{setFailed(false);setLookupFailed(false);setRetry(n=>n+1)}}>إعادة المحاولة</Button>
   </Stack>:null}
   {!rows&&!failed?<Body role="status" color="muted">جارٍ البحث…</Body>:null}
   {rows?.length===0?<Body color="muted">لا توجد منتجات مطابقة.</Body>:null}
   {rows?.map(offer=><Stack key={offer.id} background="surface" radius="card" padding="md" gap="xs">
    <Body emphasis="strong">{offer.title}</Body>
    <Body color="muted">{offer.unit} · {formatMoney(offer.priceMinor,offer.currency)}</Body>
    <Button variant="secondary" onPress={()=>setSelected(offer)}>عرض التفاصيل</Button>
   </Stack>)}
   {!term&&!complete?<Button variant="secondary" disabled={paging} onPress={()=>void next()}>
    {pageFailed?'إعادة تحميل المنتجات':'المزيد من المنتجات'}
   </Button>:null}
  </Stack>
 </Stack>;
}
