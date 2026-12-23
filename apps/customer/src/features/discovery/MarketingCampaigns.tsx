import {useEffect,useState} from 'react';
import {AppState} from 'react-native';
import {StoreCampaignSurface,StoreCampaignTerms} from '@bthwani/ui-expo/store-sections';
import type {FeaturedMarketingCampaign,PublicCampaignDetail,productClient} from '@bthwani/api-client';
import {Body,Button,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import {router} from 'expo-router';

type Client=ReturnType<typeof productClient>;
export function useFeaturedCampaigns(api:Client,refresh:number){
 const [rows,setRows]=useState<FeaturedMarketingCampaign[]>([]);
 useEffect(()=>{
  void refresh;
  let active=true;setRows([]);
  void api.featuredCampaigns().then(v=>{if(active)setRows(v)},()=>{if(active)setRows([])});
  return ()=>{active=false};
 },[api,refresh]);
 return rows;
}

function CampaignCard({api,c,marketplace,onOpen}:{api:Client;c:FeaturedMarketingCampaign;marketplace:boolean;onOpen?:(id:number)=>void}){
 const [expanded,setExpanded]=useState(false);
 const [detail,setDetail]=useState<PublicCampaignDetail|null|undefined>();
 const [busy,setBusy]=useState(false);
 const [attempt,setAttempt]=useState(0);
 useEffect(()=>{
  void attempt;
  if(!expanded)return;
  let live=true,active=AppState.currentState!=='background'&&AppState.currentState!=='inactive',generation=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  async function read(){
   const current=++generation;
   setDetail(undefined);setBusy(true);
   try{
    const result=await api.publicCampaignDetail(c.storeId,c.id,marketplace);
    if(!live||!active||current!==generation)return;
    const remaining=Date.parse(result.endsAt)-Date.now();
    if(remaining<=0){setDetail(null);return}
    setDetail(result);
    // Recheck withdrawal while the details remain open, and never display an expired offer.
    timer=setTimeout(()=>void read(),Math.min(30000,remaining));
   }catch{if(live&&active&&current===generation)setDetail(null)}
   finally{if(live&&active&&current===generation)setBusy(false)}
  }
  const sub=AppState.addEventListener('change',state=>{
   active=state==='active';generation++;
   if(timer!==undefined)clearTimeout(timer);
   setDetail(undefined);setBusy(false);
   if(active)void read();
  });
  if(active)void read();
  return ()=>{live=false;generation++;sub.remove();if(timer!==undefined)clearTimeout(timer)};
 },[api,c.storeId,c.id,marketplace,expanded,attempt]);
 return <Stack testID={`marketing-campaign-${c.id}`}>
  <StoreCampaignSurface title={c.title} storeName={c.storeName}>
   <Button compact variant="tonal" expanded={expanded} onPress={()=>setExpanded(!expanded)}>{expanded?'إغلاق تفاصيل العرض':'تفاصيل العرض'}</Button>
  {expanded?(busy?<Body role="status">جارٍ تحديث العرض.</Body>:detail===null?
   <Stack gap="xs"><Body role="alert" color="warning">العرض غير متاح أو تعذّر تحديثه.</Body>
    <Button compact variant="ghost" onPress={()=>setAttempt(n=>n+1)}>إعادة محاولة تحديث العرض</Button>
    <Button compact variant="ghost" onPress={()=>{setExpanded(false)}}>إغلاق</Button></Stack>:
   detail?<Stack gap="xs">
    <StoreCampaignTerms coupon={detail}/>
    <Button compact variant="ghost" onPress={()=>setAttempt(n=>n+1)}>تحديث تفاصيل العرض</Button>
    {onOpen?<Button compact onPress={()=>onOpen(c.storeId)}>زيارة المتجر</Button>:null}
   </Stack>:null):null}
  </StoreCampaignSurface>
 </Stack>;
}

export function MarketingCampaigns({api,rows,marketplace,onOpen}:{api:Client;rows:FeaturedMarketingCampaign[];marketplace:boolean;onOpen?:(id:number)=>void}){
 if(!rows.length)return null;
 return <Stack gap="sm">
  <SectionTitle>العروض المروّجة</SectionTitle>
  {rows.map(c=><CampaignCard key={c.id} api={api} c={c} marketplace={marketplace} onOpen={onOpen}/>)}
  {marketplace?<Button variant="ghost" onPress={()=>router.replace({pathname:'/',params:{campaigns:'1'}})}>جميع العروض المروّجة</Button>:null}
 </Stack>;
}

export function PublicCampaignBrowser({api,onOpen,cursor}:{api:Client;onOpen:(id:number)=>void;cursor?:number}){
 const [rows,setRows]=useState<PublicCampaignDetail[]>([]);
 const [next,setNext]=useState<number|null>(null);
 const [state,setState]=useState<'loading'|'ready'|'failed'>('loading');
 const [attempt,setAttempt]=useState(0);
 useEffect(()=>{
  void attempt;
  let live=true,active=AppState.currentState!=='background'&&AppState.currentState!=='inactive',generation=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  function clear(){
   if(timer!==undefined)clearTimeout(timer);
   setRows([]);setNext(null);setState('loading');
  }
  async function read(){
   const current=++generation;
   clear();
   try{
    const page=await api.publicCampaignPage(cursor);
    if(!live||!active||current!==generation)return;
    const now=Date.now();
    const eligible=page.items.filter(item=>Date.parse(item.endsAt)>now);
    setRows(eligible);setNext(page.nextBefore);setState('ready');
    const expiry=Math.min(...eligible.map(item=>Date.parse(item.endsAt)));
    timer=setTimeout(()=>void read(),Math.min(30000,Math.max(1,expiry-now)));
   }catch{if(live&&active&&current===generation)setState('failed')}
  }
  const sub=AppState.addEventListener('change',state=>{
   active=state==='active';generation++;clear();
   if(active)void read();
  });
  if(active)void read();
  return ()=>{live=false;generation++;sub.remove();if(timer!==undefined)clearTimeout(timer)};
 },[api,cursor,attempt]);
 return <Stack gap="md">
  <Button variant="ghost" onPress={()=>router.replace('/')}>العودة إلى السوق</Button>
  <SectionTitle>جميع العروض المروّجة</SectionTitle>
  <Button variant="secondary" disabled={state==='loading'} onPress={()=>setAttempt(n=>n+1)}>تحديث قائمة العروض</Button>
  {state==='loading'?<Body role="status">جارٍ تحميل العروض.</Body>:null}
  {state==='failed'?<Stack gap="xs"><Body role="alert" color="warning">تعذّر تحديث العروض.</Body>
   <Button onPress={()=>setAttempt(n=>n+1)}>إعادة المحاولة</Button></Stack>:null}
  {state==='ready'&&!rows.length?<Body>لا توجد عروض مروّجة متاحة حاليًا.</Body>:null}
  {rows.map(c=><CampaignCard key={c.id} api={api} c={c} marketplace onOpen={onOpen}/>)}
  {cursor!==undefined?<Button variant="ghost" onPress={()=>router.replace({pathname:'/',params:{campaigns:'1'}})}>العودة إلى أول العروض</Button>:null}
  {next!==null?<Button onPress={()=>router.replace({pathname:'/',params:{campaigns:'1',campaignCursor:String(next)}})}>العروض التالية</Button>:null}
 </Stack>;
}

export function StoreMarketingCampaigns({api,storeId}:{api:Client;storeId:number}){
 const [read,setRead]=useState<{id:number;rows:FeaturedMarketingCampaign[]}>();
 useEffect(()=>{
  let active=true;
  void api.publicStoreCampaigns(storeId).then(rows=>{if(active)setRead({id:storeId,rows})},()=>{if(active)setRead({id:storeId,rows:[]})});
  return ()=>{active=false};
 },[api,storeId]);
 return <MarketingCampaigns api={api} rows={read?.id===storeId?read.rows:[]} marketplace={false}/>;
}
