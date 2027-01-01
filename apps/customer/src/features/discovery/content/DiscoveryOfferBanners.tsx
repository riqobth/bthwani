import {useState} from 'react';
import {Modal,Pressable,ScrollView,View,useWindowDimensions} from 'react-native';
import {Image} from 'expo-image';
import Feather from '@expo/vector-icons/Feather';
import type {MerchandisingBanner,productClient} from '@bthwani/api-client';
import {Body,Button,Row,Stack} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';
import {radii} from '@bthwani/design-system';
import {useBannerCarousel} from './useBannerCarousel';
import {BannerMotionControl} from './BannerMotionControl';

type Client=ReturnType<typeof productClient>;

export function DiscoveryOfferImage({banner,api,onOpen,onZoomChange,compact=false}:{banner:MerchandisingBanner;api:Client;onOpen:(id:number)=>void;onZoomChange?:(open:boolean)=>void;compact?:boolean}){
 const theme=useDesignTheme();
 const [zoom,setZoom]=useState<string>();
 const [failed,setFailed]=useState<string>();
 const image=banner.image;
 const storeId=banner.destination.kind==='store'?banner.destination.storeId:undefined;
 if(!image||!storeId)return null;
 const uri=api.publicBannerImageUri(banner.id,image.digest,'discovery_offers');
 return <View testID={`discovery-offer-${banner.id}`} style={{...(compact?{height:168}:{aspectRatio:1.2}),borderRadius:radii.card,overflow:'hidden',backgroundColor:theme.tint}}>
  <Pressable accessibilityRole="link" accessibilityLabel={`فتح العرض: ${banner.title}`} onPress={()=>onOpen(storeId)}
   style={{flex:1,alignItems:'center',justifyContent:'center'}}>
   {failed!==uri?<Image source={{uri}} accessibilityLabel={image.alt} contentFit="cover" cachePolicy="none"
    onError={()=>setFailed(uri)} style={{width:'100%',height:'100%'}}/>:
    <Stack gap="xs" padding="md"><Body>{banner.title}</Body><Body color="muted">فتح المتجر</Body></Stack>}
  </Pressable>
  {failed!==uri?<Pressable accessibilityRole="button" accessibilityLabel={`تكبير صورة العرض: ${banner.title}`} onPress={()=>{setZoom(uri);onZoomChange?.(true)}}
   style={({pressed})=>({position:'absolute',bottom:0,start:0,width:48,height:48,backgroundColor:theme.overlay,
    opacity:pressed?0.75:1,alignItems:'center',justifyContent:'center',borderTopEndRadius:12})}>
   <Feather name="zoom-in" size={23} color={theme.onBrand} accessible={false}/>
  </Pressable>:<Button compact variant="secondary" onPress={()=>setFailed(undefined)}>إعادة تحميل الصورة</Button>}
  <Modal visible={zoom===uri} transparent animationType="fade" onRequestClose={()=>{setZoom(undefined);onZoomChange?.(false)}}>
   <View accessibilityViewIsModal style={{flex:1,backgroundColor:theme.overlay,justifyContent:'center',padding:20,gap:12}}>
    <Row justifyContent="flex-end"><Button onPress={()=>{setZoom(undefined);onZoomChange?.(false)}}>إغلاق الصورة</Button></Row>
    <Image source={{uri}} accessibilityLabel={image.alt} contentFit="contain" cachePolicy="none"
     style={{width:'100%',height:'65%'}}/>
   </View>
  </Modal>
 </View>;
}

export function DiscoveryOfferBanners({api,banners,onOpen,compact=false}:{api:Client;banners:MerchandisingBanner[];onOpen:(id:number)=>void;compact?:boolean}){
 const {width}=useWindowDimensions();
 const [railWidth,setRailWidth]=useState(0);
 const cardWidth=compact?railWidth:Math.min(440,Math.max(210,(width-32)*0.88));
 const rows=banners.filter(b=>b.image&&b.destination.kind==='store');
 const carousel=useBannerCarousel(rows.length,6000);
 if(!rows.length)return null;
 return <Stack gap="xs" testID="customer-discovery-offers">
  <ScrollView ref={carousel.scroll} {...carousel.scrollEvents} onLayout={event=>{setRailWidth(event.nativeEvent.layout.width);carousel.setStride((compact?event.nativeEvent.layout.width:cardWidth)+8)}}
   horizontal testID="customer-offer-manual-scroll" accessibilityLabel="تصفح عروض التسوق بالسحب"
   snapToInterval={cardWidth+8} decelerationRate="fast"
   showsHorizontalScrollIndicator={false} contentContainerStyle={{gap:8,paddingVertical:2,
    paddingEnd:rows.length>1?Math.max(0,railWidth-cardWidth-8):0}}>
   {rows.map(b=><View key={b.id} style={{width:cardWidth||1}}><DiscoveryOfferImage compact={compact} api={api} banner={b} onOpen={onOpen} onZoomChange={carousel.setPaused}/></View>)}
  </ScrollView>
  {carousel.canControl?<BannerMotionControl automatic={carousel.automatic} label="التبديل التلقائي لعروض التسوق" onToggle={carousel.toggle}/>:null}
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
