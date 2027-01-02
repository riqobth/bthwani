import {useCallback,useEffect,useState} from 'react';
import {AppState,Modal,Platform,Pressable,ScrollView,Text,View,useWindowDimensions} from 'react-native';
import {Image} from 'expo-image';
import Feather from '@expo/vector-icons/Feather';
import {useDesignTheme,useDesignTypography} from '@bthwani/ui/theme';
import {radii} from '@bthwani/design-system';
import {StoreCampaignSurface,StoreCampaignTerms} from '@bthwani/ui/store-sections';
import type {FeaturedMarketingCampaign,PublicCampaignDetail,productClient} from '@bthwani/api-client';
import {Body,Button,Row,SectionTitle,Stack} from '@bthwani/ui/components';
import {router} from 'expo-router';
import {useStoreMedia} from '../useStoreMedia';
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
    <Button compact variant="secondary" onPress={()=>setAttempt(n=>n+1)}>إعادة محاولة تحديث العرض</Button>
    <Button compact variant="secondary" onPress={()=>{setExpanded(false)}}>إغلاق</Button></Stack>:
   detail?<Stack gap="xs">
    <CampaignTerms api={api} detail={detail}/>
    <Button compact variant="secondary" onPress={()=>setAttempt(n=>n+1)}>تحديث تفاصيل العرض</Button>
    {onOpen?<Button compact onPress={()=>onOpen(c.storeId,c.id)}>زيارة المتجر</Button>:null}
   </Stack>:null):null}
  </StoreCampaignSurface>
 </Stack>;
}

function CampaignImagePreview({c,imageUri,onClose}:{c:FeaturedMarketingCampaign;imageUri:string;onClose:()=>void}){
 const theme=useDesignTheme(),typeStyle=useDesignTypography();
 return <View role="dialog" accessibilityRole="dialog" accessibilityLabel={`صورة عرض متجر ${c.storeName}`}
  aria-modal={true} style={{flex:1,backgroundColor:theme.overlay,justifyContent:'center',padding:20,gap:16}}>
  <Row alignItems="center" justifyContent="space-between" gap="sm">
   <Text style={[typeStyle('caption'),{color:theme.text,backgroundColor:theme.surface,padding:6}]}>{`${c.storeName} · ${c.title}`}</Text>
   <Button compact variant="secondary" onPress={onClose}>إغلاق الصورة</Button>
  </Row>
  <View accessible={false} aria-hidden accessibilityElementsHidden importantForAccessibility="no-hide-descendants"
   style={{width:'100%',height:'65%'}}>
   <Image source={{uri:imageUri}} contentFit="contain" accessible={false} style={{width:'100%',height:'100%'}}/>
  </View>
 </View>;
}

function CampaignVisualCard({c,imageUri,logoUri,selected,onSelect}:{c:FeaturedMarketingCampaign;imageUri?:string;logoUri?:string;selected:boolean;onSelect:()=>void}){
 const theme=useDesignTheme(),typeStyle=useDesignTypography(),viewportWidth=useWindowDimensions().width;
 const cardWidth=Math.min(300,Math.max(248,viewportWidth-96));
 const [failedUri,setFailedUri]=useState<string>();
 const [enlarged,setEnlarged]=useState(false);
 const imageAvailable=!!imageUri&&failedUri!==imageUri;
 useEffect(()=>{
  if(!enlarged||Platform.OS!=='web')return;
  const close=(event:KeyboardEvent)=>{if(event.key==='Escape')setEnlarged(false)};
  window.addEventListener('keydown',close);
  return()=>window.removeEventListener('keydown',close);
 },[enlarged]);
 return <View testID={`marketing-campaign-card-${c.id}`} style={{width:cardWidth,borderRadius:radii.card,overflow:'hidden',
  borderWidth:1,borderColor:selected?theme.accent:theme.border,backgroundColor:theme.surface}}>
  <View style={{aspectRatio:1.18,backgroundColor:theme.tint,overflow:'hidden',alignItems:'center',justifyContent:'center'}}>
   {imageAvailable?<View accessible={false} aria-hidden accessibilityElementsHidden importantForAccessibility="no-hide-descendants"
    style={{width:'100%',height:'100%'}}><Image source={{uri:imageUri}} contentFit="cover" accessible={false}
    onError={()=>setFailedUri(imageUri)} style={{width:'100%',height:'100%'}}/></View>:
    <View accessible={false} accessibilityElementsHidden importantForAccessibility="no-hide-descendants"
     style={{width:'100%',height:'100%',alignItems:'center',justifyContent:'center',gap:8,backgroundColor:theme.tint}}>
     <View style={{width:48,height:48,borderRadius:radii.control,alignItems:'center',justifyContent:'center',backgroundColor:theme.surface}}>
      <Feather name="tag" size={24} color={theme.accent} accessible={false}/>
     </View>
     <Text style={[typeStyle('caption'),{color:theme.accent,fontWeight:'700'}]}>عرض من متجر بثواني</Text>
    </View>}
   {imageAvailable?<>
    <View accessible={false} accessibilityElementsHidden importantForAccessibility="no-hide-descendants"
     style={{position:'absolute',top:10,end:10,start:10,alignItems:'flex-end'}}>
     <View style={{maxWidth:'88%',paddingHorizontal:10,paddingVertical:6,borderRadius:radii.control,backgroundColor:theme.surface}}>
      <Text numberOfLines={2} style={[typeStyle('caption'),{color:theme.accent,fontWeight:'700'}]}>{c.title}</Text>
     </View>
    </View>
    <View accessible={false} aria-hidden accessibilityElementsHidden importantForAccessibility="no-hide-descendants"
     style={{position:'absolute',bottom:10,start:10,end:54,flexDirection:'row',alignItems:'center',gap:8,
      alignSelf:'flex-start',backgroundColor:theme.overlay,borderRadius:radii.control,padding:6}}>
     {logoUri?<Image source={{uri:logoUri}} contentFit="cover" accessible={false}
      style={{width:36,height:36,borderRadius:18,backgroundColor:theme.surface}}/>:null}
     <Text numberOfLines={1} style={[typeStyle('caption'),{color:theme.onBrand,fontWeight:'700',flexShrink:1}]}>{c.storeName}</Text>
    </View>
    <Pressable accessibilityRole="button" accessibilityLabel={`تكبير صورة متجر ${c.storeName}`}
     onPress={()=>setEnlarged(true)} style={({pressed})=>({position:'absolute',bottom:0,end:0,width:48,height:48,
     alignItems:'center',justifyContent:'center',backgroundColor:theme.overlay,opacity:pressed?0.75:1})}>
    <Feather name="zoom-in" size={22} color={theme.onBrand} accessible={false}/>
    </Pressable>
   </>:null}
  </View>
  <Pressable accessible accessibilityRole="button" accessibilityLabel={`${c.title}، ${c.storeName}، تفاصيل العرض`}
   accessibilityHint="عرض تفاصيل الحملة" accessibilityState={{expanded:selected}} aria-expanded={selected} onPress={onSelect}
   style={({pressed})=>({opacity:pressed?0.86:1})}>
   <Stack padding="md" gap="xs">
    <Text numberOfLines={2} ellipsizeMode="tail" style={[typeStyle('strong'),{color:theme.text}]}>{c.title}</Text>
    <Body size="caption" color="muted">{c.storeName}</Body>
   </Stack>
  </Pressable>
  {imageAvailable&&enlarged?(Platform.OS==='web'?
   <View style={{position:'fixed' as 'absolute',inset:0,zIndex:10000}}>
    <CampaignImagePreview c={c} imageUri={imageUri} onClose={()=>setEnlarged(false)}/>
   </View>:
   <Modal visible transparent animationType="fade" onRequestClose={()=>setEnlarged(false)}>
    <CampaignImagePreview c={c} imageUri={imageUri} onClose={()=>setEnlarged(false)}/>
   </Modal>):null}
 </View>;
}

export function MarketingCampaigns({api,rows,discovery,onOpen}:{api:Client;rows:FeaturedMarketingCampaign[];discovery:boolean;onOpen?:(id:number,campaignId:number)=>void}){
 const [selected,setSelected]=useState<number|null>(null);
 const campaign=rows.find(c=>c.id===selected);
 const mediaIds=discovery?[...new Set(rows.map(row=>row.storeId))]:[];
 const publicMedia=useStoreMedia(api,mediaIds);
 const covers=new Map(publicMedia.rows.map(row=>[row.storeId,row.cover]));
 const logos=new Map(publicMedia.rows.map(row=>[row.storeId,row.logo]));
 if(!rows.length)return null;
 if(discovery)return <Stack gap="xs" testID="customer-promo-campaigns-strip">
  {!campaign?<GentlePromoPopup campaigns={rows} onOpen={onOpen}/>:null}
  <Row alignItems="center" justifyContent="space-between" gap="sm">
   <Body emphasis="strong" size="caption">العروض والخصومات</Body>
   <Button compact variant="secondary" onPress={()=>router.push({pathname:'/',params:{campaigns:'1'}})}>جميع العروض المروّجة</Button>
  </Row>
  <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{gap:12,alignItems:'stretch',paddingHorizontal:2,paddingVertical:2}}>
   {rows.map(c=>{
    const cover=covers.get(c.storeId),logo=logos.get(c.storeId);
    return <CampaignVisualCard key={c.id} c={c}
     imageUri={cover?api.storeMediaImageUri(c.storeId,'cover',cover.digest):undefined}
     logoUri={logo?api.storeMediaImageUri(c.storeId,'logo',logo.digest):undefined}
     selected={selected===c.id} onSelect={()=>setSelected(c.id)}/>;
   })}
  </ScrollView>
  {publicMedia.failed?<Button compact variant="secondary" onPress={publicMedia.retry}>إعادة تحميل صور العروض</Button>:null}
  {campaign?<Stack gap="xs">
   <CampaignCard key={campaign.id} api={api} c={campaign} discovery onOpen={onOpen} initialExpanded/>
   <Button compact variant="secondary" onPress={()=>setSelected(null)}>إغلاق تفاصيل الحملة</Button>
  </Stack>:null}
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
  <Button compact variant="secondary" onPress={()=>router.replace('/')}>العودة إلى الرئيسية</Button>
  <SectionTitle>جميع العروض المروّجة</SectionTitle>
  <Button variant="secondary" disabled={state==='loading'} onPress={()=>setAttempt(n=>n+1)}>تحديث قائمة العروض</Button>
  {state==='loading'?<Body role="status">جارٍ تحميل العروض.</Body>:null}
  {state==='failed'?<Stack gap="xs"><Body role="alert" color="warning">تعذّر تحديث العروض.</Body>
   <Button onPress={()=>setAttempt(n=>n+1)}>إعادة المحاولة</Button></Stack>:null}
  {state==='ready'&&!rows.length?<Body>لا توجد عروض مروّجة متاحة حاليًا.</Body>:null}
  {rows.map(c=><CampaignCard key={c.id} api={api} c={c} discovery onOpen={onOpen}/>)}
  {cursor!==undefined?<Button compact variant="secondary" onPress={()=>router.replace({pathname:'/',params:{campaigns:'1'}})}>العودة إلى أول العروض</Button>:null}
   {next!==null?<Button onPress={()=>router.push({pathname:'/',params:{campaigns:'1',campaignCursor:String(next)}})}>العروض التالية</Button>:null}
 </Stack>;
}

export function StoreMarketingCampaigns({api,storeId}:{api:Client;storeId:number}){
 const read=useCallback(()=>api.publicStoreCampaigns(storeId),[api,storeId]);
 const rows=usePublicCampaignFeed(read);
 return <MarketingCampaigns api={api} rows={rows} discovery={false}/>;
}
