import {useEffect,useState} from 'react';
import Feather from '@expo/vector-icons/Feather';
import type {FeaturedMarketingCampaign,productClient} from '@bthwani/api-client';
import {Body,Button,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import {useDesignTheme} from '@bthwani/ui-expo/theme';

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
export function MarketingCampaigns({rows,onOpen}:{rows:FeaturedMarketingCampaign[];onOpen?:(id:number)=>void}){
 const theme=useDesignTheme();
 if(!rows.length)return null;
 return <Stack gap="sm">
  <SectionTitle>العروض المروّجة</SectionTitle>
  {rows.map(c=><Stack key={c.id} testID={`marketing-campaign-${c.id}`} background="tint" radius="card" padding="md" gap="sm">
   <Stack flexDirection="row" alignItems="center" gap="sm">
    <Feather name="tag" size={22} color={theme.accent}/>
    <Stack flex={1} gap="xs">
     <Body emphasis="strong">{c.title}</Body>
     <Body color="muted">{c.storeName} · رمز الكوبون {c.code}</Body>
    </Stack>
   </Stack>
   {onOpen?<Button compact variant="tonal" onPress={()=>onOpen(c.storeId)}>زيارة المتجر</Button>:null}
  </Stack>)}
 </Stack>;
}
export function StoreMarketingCampaigns({api,storeId}:{api:Client;storeId:number}){
 const [read,setRead]=useState<{id:number;rows:FeaturedMarketingCampaign[]}>();
 useEffect(()=>{
  let active=true;
  void api.publicStoreCampaigns(storeId).then(rows=>{if(active)setRead({id:storeId,rows})},()=>{if(active)setRead({id:storeId,rows:[]})});
  return ()=>{active=false};
 },[api,storeId]);
 return <MarketingCampaigns rows={read?.id===storeId?read.rows:[]}/>;
}
