import {useCallback,useEffect,useState} from 'react';
import {AppState,Pressable,ScrollView,Text,View} from 'react-native';
import Feather from '@expo/vector-icons/Feather';
import {useDesignTheme,useDesignTypography} from '@bthwani/ui/theme';
import {StoreCampaignSurface,StoreCampaignTerms} from '@bthwani/ui/store-sections';
import type {FeaturedMarketingCampaign,PublicCampaignDetail,productClient} from '@bthwani/api-client';
import {Body,Button,SectionTitle,Stack} from '@bthwani/ui/components';
import {router} from 'expo-router';
import {usePublicCampaignFeed,usePublicContentPage} from './usePublicContentFeed';
import {GentlePromoPopup} from './GentlePromoPopup';

type Client=ReturnType<typeof productClient>;
function CampaignTerms({api,detail}:{api:Client;detail:PublicCampaignDetail}){
 const ids=[...new Set([...(detail.quantityOffer?.qualifyingItemIds??[]),...(detail.quantityOffer?.rewardItemIds??[])])].sort((a,b)=>a-b);
 const key=JSON.stringify(ids);
 const [resolved,setResolved]=useState<{store:number;key:string;names:Record<number,string>}|null>(null);
 useEffect(()=>{
  let active=true;
  const wanted=JSON.parse(key) as number[];
  if(!wanted.length)return;
  const batches=Array.from({length:Math.ceil(wanted.length/50)},(_,i)=>wanted.slice(i*50,(i+1)*50));
  void Promise.all(batches.map(batch=>api.catalogueLookup(detail.storeId,batch))).then(rows=>{
   if(active)setResolved({store:detail.storeId,key,names:Object.fromEntries(rows.flat().map(item=>[item.id,item.title]))});
  },()=>{});
  return ()=>{active=false};
 },[api,detail.storeId,key]);
 return <StoreCampaignTerms coupon={detail} itemNames={resolved?.store===detail.storeId&&resolved.key===key?resolved.names:undefined}/>;
}
export function useFeaturedCampaigns(api:Client,refresh:number,enabled=true){
 const read=useCallback(()=>enabled?api.featuredCampaigns():Promise.resolve([]),[api,enabled]);
 return usePublicCampaignFeed(read,refresh);
}

function CampaignCard({api,c,discovery,onOpen,initialExpanded=false}:{api:Client;c:FeaturedMarketingCampaign;discovery:boolean;onOpen?:(id:number,campaignId:number)=>void;initialExpanded?:boolean}){
 const [expanded,setExpanded]=useState(initialExpanded);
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
    const result=await api.publicCampaignDetail(c.storeId,c.id,discovery);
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
 },[api,c.storeId,c.id,discovery,expanded,attempt]);
 return <Stack testID={`marketing-campaign-${c.id}`}>
  <StoreCampaignSurface title={c.title} storeName={c.storeName}>
   <Button compact variant="tonal" expanded={expanded} onPress={()=>setExpanded(!expanded)}>{expanded?'إغلاق تفاصيل العرض':'تفاصيل العرض'}</Button>
  {expanded?(busy?<Body role="status">جارٍ تحديث العرض.</Body>:detail===null?
   <Stack gap="xs"><Body role="alert" color="warning">العرض غير متاح أو تعذّر تحديثه.</Body>
    <Button compact variant="ghost" onPress={()=>setAttempt(n=>n+1)}>إعادة محاولة تحديث العرض</Button>
    <Button compact variant="ghost" onPress={()=>{setExpanded(false)}}>إغلاق</Button></Stack>:
   detail?<Stack gap="xs">
    <CampaignTerms api={api} detail={detail}/>
    <Button compact variant="ghost" onPress={()=>setAttempt(n=>n+1)}>تحديث تفاصيل العرض</Button>
    {onOpen?<Button compact onPress={()=>onOpen(c.storeId,c.id)}>زيارة المتجر</Button>:null}
   </Stack>:null):null}
  </StoreCampaignSurface>
 </Stack>;
}

function CompactPromoPill({c,onSelect}:{c:FeaturedMarketingCampaign;onSelect:(id:number)=>void}){
 const theme=useDesignTheme(),typeStyle=useDesignTypography();
 return <Pressable accessibilityRole="button" accessibilityLabel={`${c.title} · ${c.storeName}`}
  onPress={()=>onSelect(c.id)}
  style={({pressed})=>({flexDirection:'row',alignItems:'center',gap:10,width:296,
   backgroundColor:pressed?theme.control:theme.tint,borderWidth:1,borderColor:theme.border,
   borderRadius:14,paddingHorizontal:12,paddingVertical:10})}>
  <View style={{width:36,height:36,borderRadius:10,backgroundColor:theme.surface,alignItems:'center',justifyContent:'center'}}>
   <Feather name="tag" size={18} color={theme.accent}/>
  </View>
  <View style={{flex:1,minWidth:0}}>
   <Text numberOfLines={1} ellipsizeMode="tail" style={[typeStyle('caption'),{color:theme.accent,fontWeight:'700'}]}>{c.title}</Text>
   <Text numberOfLines={1} ellipsizeMode="tail" style={[typeStyle('caption'),{color:theme.muted}]}>{`${c.storeName} · ${c.code}`}</Text>
  </View>
  <View style={{backgroundColor:theme.accent,borderRadius:999,paddingHorizontal:10,paddingVertical:5}}>
   <Text style={[typeStyle('caption'),{color:theme.surface,fontWeight:'700',fontSize:11}]}>عرض</Text>
  </View>
 </Pressable>;
}

export function MarketingCampaigns({api,rows,discovery,onOpen}:{api:Client;rows:FeaturedMarketingCampaign[];discovery:boolean;onOpen?:(id:number,campaignId:number)=>void}){
 const [selected,setSelected]=useState<number|null>(null);
 const campaign=rows.find(c=>c.id===selected);
 if(!rows.length)return null;
 if(discovery)return <Stack gap="sm" testID="customer-promo-campaigns-strip">
  {!campaign?<GentlePromoPopup campaigns={rows} onOpen={onOpen}/>:null}
  <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{gap:8,alignItems:'center'}}>
   {rows.map(c=><CompactPromoPill key={c.id} c={c} onSelect={setSelected}/>)}
  </ScrollView>
  {campaign?<Stack gap="xs">
   <CampaignCard key={campaign.id} api={api} c={campaign} discovery onOpen={onOpen} initialExpanded/>
   <Button compact variant="ghost" onPress={()=>setSelected(null)}>إغلاق تفاصيل الحملة</Button>
  </Stack>:null}
  <Button compact variant="ghost" onPress={()=>router.push({pathname:'/',params:{campaigns:'1'}})}>جميع العروض المروّجة</Button>
 </Stack>;
 return <Stack gap="sm">
  <SectionTitle>العروض المروّجة</SectionTitle>
  {rows.map(c=><CampaignCard key={c.id} api={api} c={c} discovery={false} onOpen={onOpen}/>)}
 </Stack>;
}

export function PublicCampaignBrowser({api,onOpen,cursor}:{api:Client;onOpen:(id:number,campaignId:number)=>void;cursor?:number}){
 const [attempt,setAttempt]=useState(0);
 const read=useCallback(()=>api.publicCampaignPage(cursor),[api,cursor]);
 const result=usePublicContentPage(read,attempt);
 const state=result.state;
 const rows=result.state==='ready'?result.page.items:[];
 const next=result.state==='ready'?result.page.nextBefore:null;
 return <Stack gap="md">
  <Button variant="ghost" onPress={()=>router.replace('/')}>العودة إلى الرئيسية</Button>
  <SectionTitle>جميع العروض المروّجة</SectionTitle>
  <Button variant="secondary" disabled={state==='loading'} onPress={()=>setAttempt(n=>n+1)}>تحديث قائمة العروض</Button>
  {state==='loading'?<Body role="status">جارٍ تحميل العروض.</Body>:null}
  {state==='failed'?<Stack gap="xs"><Body role="alert" color="warning">تعذّر تحديث العروض.</Body>
   <Button onPress={()=>setAttempt(n=>n+1)}>إعادة المحاولة</Button></Stack>:null}
  {state==='ready'&&!rows.length?<Body>لا توجد عروض مروّجة متاحة حاليًا.</Body>:null}
  {rows.map(c=><CampaignCard key={c.id} api={api} c={c} discovery onOpen={onOpen}/>)}
  {cursor!==undefined?<Button variant="ghost" onPress={()=>router.replace({pathname:'/',params:{campaigns:'1'}})}>العودة إلى أول العروض</Button>:null}
   {next!==null?<Button onPress={()=>router.push({pathname:'/',params:{campaigns:'1',campaignCursor:String(next)}})}>العروض التالية</Button>:null}
 </Stack>;
}

export function StoreMarketingCampaigns({api,storeId}:{api:Client;storeId:number}){
 const read=useCallback(()=>api.publicStoreCampaigns(storeId),[api,storeId]);
 const rows=usePublicCampaignFeed(read);
 return <MarketingCampaigns api={api} rows={rows} discovery={false}/>;
}
