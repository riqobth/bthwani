import {useState} from 'react';
import {Platform,Pressable,ScrollView,View} from 'react-native';
import {Image} from 'expo-image';
import type {MerchandisingBanner} from '@bthwani/api-client';
import {Body,Button} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';
import {radii} from '@bthwani/design-system';
import {useBannerCarousel} from './useBannerCarousel';
import {BannerMotionControl} from './BannerMotionControl';

function HomeBanner({banner,uri,onOpen}:{banner:MerchandisingBanner;uri?:string;onOpen:()=>void}){
 const theme=useDesignTheme();
 const [failed,setFailed]=useState<string>();
 const image=uri&&failed!==uri;
 const clickable=banner.destination.kind!=='none';
 const content=image?<Image source={{uri}} accessibilityLabel={banner.image?.alt||banner.title}
  contentFit="cover" cachePolicy="none" onError={()=>setFailed(uri)}
  style={{width:'100%',aspectRatio:5}}/>:
  <View style={{padding:16,backgroundColor:theme.tint,gap:4}}>
   <Body emphasis="strong">{banner.title}</Body>
   {banner.subtitle?<Body>{banner.subtitle}</Body>:null}
  </View>;
 return <View style={{borderRadius:radii.card,overflow:'hidden',backgroundColor:theme.surface}}>
  {clickable?<Pressable accessibilityRole="link" accessibilityLabel={`فتح وجهة اللافتة: ${banner.title}`}
   onPress={onOpen}>{content}</Pressable>:content}
  {uri&&!image?<Button compact variant="ghost" onPress={()=>setFailed(undefined)}>إعادة تحميل الصورة</Button>:null}
 </View>;
}

// Home announcements use the published artwork as the entire card.
export function HomeDiscoveryBannerRail({banners,onOpen,imageUri}:{banners:MerchandisingBanner[];
 onOpen:(banner:MerchandisingBanner)=>void;imageUri:(id:number,digest:string)=>string}){
 const [width,setWidth]=useState(0);
 const cardWidth=width*(banners.length>1?0.94:1);
 const carousel=useBannerCarousel(banners.length,5000);
 if(!banners.length)return null;
 return <View testID="customer-merchandising-banners" onLayout={e=>setWidth(e.nativeEvent.layout.width)}>
  {width>0?<ScrollView ref={carousel.scroll} horizontal showsHorizontalScrollIndicator={false}
   {...carousel.scrollEvents} onLayout={()=>carousel.setStride(cardWidth+8)}
   tabIndex={Platform.OS==='web'?0:undefined}
   accessibilityLabel="إعلانات الرئيسية، اسحب لتصفح المزيد"
   snapToInterval={cardWidth+8} decelerationRate="fast"
   contentContainerStyle={{gap:8,paddingHorizontal:width*0.01,paddingVertical:2}}>
   {banners.map(banner=><View key={banner.id} style={{width:cardWidth}}>
    <HomeBanner banner={banner} uri={banner.image?imageUri(banner.id,banner.image.digest):undefined}
     onOpen={()=>onOpen(banner)}/>
   </View>)}
  </ScrollView>:null}
  {carousel.canControl?<BannerMotionControl automatic={carousel.automatic} label="التبديل التلقائي لإعلانات الرئيسية" onToggle={carousel.toggle}/>:null}
 </View>;
}
