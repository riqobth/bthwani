import type {productClient} from '@bthwani/api-client';
import {Body,Button,SectionTitle,Stack} from '@bthwani/ui/components';
import {router} from 'expo-router';
import {useCallback,useState} from 'react';
import {DiscoveryOfferGrid} from './DiscoveryOfferBanners';
import {usePublicContentPage} from './usePublicContentFeed';

export function PublicBannerBrowser({api,cursor,onOpen}:{api:ReturnType<typeof productClient>;cursor?:number;onOpen:(id:number)=>void}){
 const [attempt,setAttempt]=useState(0);
 const read=useCallback(()=>api.publicBannerPage('discovery_offers',cursor),[api,cursor]);
 const result=usePublicContentPage(read,attempt);
 const state=result.state;
 const rows=result.state==='ready'?result.page.items:[];
 const next=result.state==='ready'?result.page.nextBefore:null;
 return <Stack gap="md">
  <Button variant="ghost" onPress={()=>router.replace('/')}>العودة إلى الرئيسية</Button>
  <SectionTitle>كل عروض التسوق</SectionTitle>
  {state==='loading'?<Body role="status">جارٍ تحميل اللافتات.</Body>:null}
  {state==='failed'?<Stack gap="xs"><Body role="alert">تعذّر تحديث اللافتات.</Body>
   <Button onPress={()=>setAttempt(n=>n+1)}>إعادة المحاولة</Button></Stack>:null}
  {state==='ready'&&!rows.length?<Body>لا توجد لافتات مصوّرة متاحة حاليًا.</Body>:null}
  <DiscoveryOfferGrid api={api} banners={rows} onOpen={onOpen}/>
  {cursor!==undefined?<Button variant="ghost" onPress={()=>router.replace({pathname:'/',params:{bannerOffers:'1'}})}>العودة إلى أول العروض</Button>:null}
  {next!==null?<Button onPress={()=>router.replace({pathname:'/',params:{bannerOffers:'1',bannerCursor:String(next)}})}>العروض التالية</Button>:null}
 </Stack>;
}
