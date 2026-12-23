import {useEffect,useState} from 'react';
import Feather from '@expo/vector-icons/Feather';
import {formatMoney,type FeaturedMarketingCampaign,type PublicCampaignDetail,type productClient} from '@bthwani/api-client';
import {Body,Button,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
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
 const theme=useDesignTheme();
 const [expanded,setExpanded]=useState(false);
 const [detail,setDetail]=useState<PublicCampaignDetail|null|undefined>();
 const [busy,setBusy]=useState(false);
 async function open(){
  if(busy)return;
  if(expanded){setExpanded(false);return}
  setExpanded(true);setDetail(undefined);setBusy(true);
  try{setDetail(await api.publicCampaignDetail(c.storeId,c.id,marketplace))}
  catch{setDetail(null)}
  finally{setBusy(false)}
 }
 return <Stack testID={`marketing-campaign-${c.id}`} background="tint" radius="card" padding="md" gap="sm">
  <Stack flexDirection="row" alignItems="center" gap="sm">
   <Feather name="tag" size={22} color={theme.accent}/>
   <Stack flex={1} gap="xs">
    <Body emphasis="strong">{c.title}</Body><Body color="muted">{c.storeName}</Body>
   </Stack>
  </Stack>
  <Button compact variant="tonal" expanded={expanded} onPress={()=>void open()}>{expanded?'إغلاق تفاصيل العرض':'تفاصيل العرض'}</Button>
  {expanded?(busy?<Body role="status">جارٍ تحديث العرض.</Body>:detail===null?
   <Stack gap="xs"><Body role="alert" color="warning">العرض غير متاح أو تعذّر تحديثه.</Body>
    <Button compact variant="ghost" onPress={()=>{setExpanded(false)}}>إغلاق</Button></Stack>:
   detail?<Stack gap="xs">
    <Body>رمز الكوبون {detail.code}</Body>
    <Body>{detail.discountType==='percent_bps'?`خصم ${detail.discountValue/100}٪`:
     `خصم ${formatMoney(detail.discountValue,detail.currency!)}`}</Body>
    {detail.minSubtotalMinor>0?<Body color="muted">الحد الأدنى للسلة {detail.currency?
     formatMoney(detail.minSubtotalMinor,detail.currency):`${detail.minSubtotalMinor} وحدة نقدية صغرى من عملة الطلب`}</Body>:null}
    <Body color="muted">يتحقق الخصم النهائي عند مراجعة السلة وفق شروط الكوبون.</Body>
    {onOpen?<Button compact onPress={()=>onOpen(c.storeId)}>زيارة المتجر</Button>:null}
   </Stack>:null):null}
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
 const [rows,setRows]=useState<FeaturedMarketingCampaign[]>([]);
 const [next,setNext]=useState<number|null>(null);
 const [state,setState]=useState<'loading'|'ready'|'failed'>('loading');
 const [attempt,setAttempt]=useState(0);
 useEffect(()=>{
  void attempt;
  let active=true;setState('loading');setRows([]);setNext(null);
  void api.publicCampaignPage(cursor).then(page=>{
   if(active){setRows(page.items);setNext(page.nextBefore);setState('ready')}
  },()=>{if(active)setState('failed')});
  return ()=>{active=false};
 },[api,cursor,attempt]);
 return <Stack gap="md">
  <Button variant="ghost" onPress={()=>router.replace('/')}>العودة إلى السوق</Button>
  <SectionTitle>جميع العروض المروّجة</SectionTitle>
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
