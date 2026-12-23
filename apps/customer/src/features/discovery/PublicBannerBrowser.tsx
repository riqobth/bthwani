import type {MerchandisingBanner,productClient} from '@bthwani/api-client';
import {Body,Button,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import {router} from 'expo-router';
import {useEffect,useState} from 'react';
import {MarketplaceBanner,openMarketplaceBanner} from './MarketplaceBanner';

export function PublicBannerBrowser({api,cursor,onOpen}:{api:ReturnType<typeof productClient>;cursor?:number;onOpen:(id:number)=>void}){
 const [rows,setRows]=useState<MerchandisingBanner[]>([]);
 const [next,setNext]=useState<number|null>(null);
 const [state,setState]=useState<'loading'|'ready'|'failed'>('loading');
 const [attempt,setAttempt]=useState(0);
 useEffect(()=>{
  void attempt;
  let active=true;setState('loading');setRows([]);setNext(null);
  void api.publicBannerPage(cursor).then(page=>{
   if(active){setRows(page.items);setNext(page.nextBefore);setState('ready');}
  },()=>{if(active)setState('failed');});
  return()=>{active=false;};
 },[api,cursor,attempt]);
 return <Stack gap="md">
  <Button variant="ghost" onPress={()=>router.replace('/')}>العودة إلى السوق</Button>
  <SectionTitle>جميع اللافتات المصوّرة</SectionTitle>
  {state==='loading'?<Body role="status">جارٍ تحميل اللافتات.</Body>:null}
  {state==='failed'?<Stack gap="xs"><Body role="alert">تعذّر تحديث اللافتات.</Body>
   <Button onPress={()=>setAttempt(n=>n+1)}>إعادة المحاولة</Button></Stack>:null}
  {state==='ready'&&!rows.length?<Body>لا توجد لافتات مصوّرة متاحة حاليًا.</Body>:null}
  {rows.map(banner=><MarketplaceBanner key={banner.id} banner={banner}
   imageUri={banner.image?api.publicBannerImageUri(banner.id,banner.image.digest):undefined} imageAlt={banner.image?.alt}
   onOpen={()=>openMarketplaceBanner(banner,onOpen)}/>)}
  {cursor!==undefined?<Button variant="ghost" onPress={()=>router.replace({pathname:'/',params:{bannerOffers:'1'}})}>العودة إلى أول اللافتات</Button>:null}
  {next!==null?<Button onPress={()=>router.replace({pathname:'/',params:{bannerOffers:'1',bannerCursor:String(next)}})}>اللافتات التالية</Button>:null}
 </Stack>;
}
