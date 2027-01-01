import {useState} from 'react';
import {Modal,Pressable,ScrollView,View,useWindowDimensions} from 'react-native';
import {Image} from 'expo-image';
import Feather from '@expo/vector-icons/Feather';
import type {MerchandisingBanner,productClient} from '@bthwani/api-client';
import {Body,Button,Row,Stack} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';
import {radii} from '@bthwani/design-system';
import {router} from 'expo-router';

type Client=ReturnType<typeof productClient>;

export function DiscoveryOfferImage({banner,api,onOpen}:{banner:MerchandisingBanner;api:Client;onOpen:(id:number)=>void}){
 const theme=useDesignTheme();
 const [zoom,setZoom]=useState<string>();
 const [failed,setFailed]=useState<string>();
 const image=banner.image;
 const storeId=banner.destination.kind==='store'?banner.destination.storeId:undefined;
 if(!image||!storeId)return null;
 const uri=api.publicBannerImageUri(banner.id,image.digest,'discovery_offers');
 return <View testID={`discovery-offer-${banner.id}`} style={{aspectRatio:1.2,borderRadius:radii.card,overflow:'hidden',backgroundColor:theme.tint}}>
  <Pressable accessibilityRole="link" accessibilityLabel={`فتح العرض: ${banner.title}`} onPress={()=>onOpen(storeId)}
   style={{flex:1,alignItems:'center',justifyContent:'center'}}>
   {failed!==uri?<Image source={{uri}} accessibilityLabel={image.alt} contentFit="cover" cachePolicy="none"
    onError={()=>setFailed(uri)} style={{width:'100%',height:'100%'}}/>:
    <Stack gap="xs" padding="md"><Body>{banner.title}</Body><Body color="muted">فتح المتجر</Body></Stack>}
  </Pressable>
  {failed!==uri?<Pressable accessibilityRole="button" accessibilityLabel={`تكبير صورة العرض: ${banner.title}`} onPress={()=>setZoom(uri)}
   style={({pressed})=>({position:'absolute',bottom:0,start:0,width:48,height:48,backgroundColor:theme.overlay,
    opacity:pressed?0.75:1,alignItems:'center',justifyContent:'center',borderTopEndRadius:12})}>
   <Feather name="zoom-in" size={23} color={theme.onBrand} accessible={false}/>
  </Pressable>:<Button compact variant="secondary" onPress={()=>setFailed(undefined)}>إعادة تحميل الصورة</Button>}
  <Modal visible={zoom===uri} transparent animationType="fade" onRequestClose={()=>setZoom(undefined)}>
   <View accessibilityViewIsModal style={{flex:1,backgroundColor:theme.overlay,justifyContent:'center',padding:20,gap:12}}>
    <Row justifyContent="flex-end"><Button onPress={()=>setZoom(undefined)}>إغلاق الصورة</Button></Row>
    <Image source={{uri}} accessibilityLabel={image.alt} contentFit="contain" cachePolicy="none"
     style={{width:'100%',height:'65%'}}/>
   </View>
  </Modal>
 </View>;
}

export function DiscoveryOfferBanners({api,banners,onOpen,onCampaigns}:{api:Client;banners:MerchandisingBanner[];onOpen:(id:number)=>void;onCampaigns?:()=>void}){
 const {width}=useWindowDimensions();
 const cardWidth=Math.min(440,Math.max(210,(width-32)*0.74));
 const rows=banners.filter(b=>b.image&&b.destination.kind==='store');
 if(!rows.length)return null;
 return <Stack gap="xs" testID="customer-discovery-offers">
  <Row alignItems="center" justifyContent="space-between">
   <Body emphasis="strong">عروض التسوق</Body>
   <Row alignItems="center" gap="xs">
    {onCampaigns?<Button compact variant="ghost" onPress={onCampaigns}>العروض المروّجة</Button>:null}
    <Button compact variant="ghost" onPress={()=>router.push({pathname:'/',params:{bannerOffers:'1'}})}>كل العروض</Button>
   </Row>
  </Row>
  <ScrollView horizontal testID="customer-offer-manual-scroll" accessibilityLabel="تصفح عروض التسوق بالسحب"
   showsHorizontalScrollIndicator={false} contentContainerStyle={{gap:12,paddingVertical:2}}>
   {rows.map(b=><View key={b.id} style={{width:cardWidth}}><DiscoveryOfferImage api={api} banner={b} onOpen={onOpen}/></View>)}
  </ScrollView>
 </Stack>;
}

export function DiscoveryOfferGrid({api,banners,onOpen}:{api:Client;banners:MerchandisingBanner[];onOpen:(id:number)=>void}){
 const {width}=useWindowDimensions();
 const columns=width>=1100?3:2;
 return <View style={{flexDirection:'row',flexWrap:'wrap',gap:12}}>
  {banners.map(b=><View key={b.id} style={{flexBasis:columns===3?'30%':'46%',flexGrow:1,maxWidth:columns===3?'33%':'50%'}}>
   <DiscoveryOfferImage api={api} banner={b} onOpen={onOpen}/>
  </View>)}
 </View>;
}
