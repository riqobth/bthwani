import {useEffect,useRef,useState,type ComponentRef} from 'react';
import {AccessibilityInfo,Platform,Pressable,ScrollView,View} from 'react-native';
import {Image} from 'expo-image';
import type {MerchandisingBanner} from '@bthwani/api-client';
import {Body,Button} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';
import {radii} from '@bthwani/design-system';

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
 const [automatic,setAutomatic]=useState(false);
 const [reducedMotion,setReducedMotion]=useState(false);
 const [interacting,setInteracting]=useState(false);
 const scroll=useRef<ComponentRef<typeof ScrollView>>(null);
 const index=useRef(0);
 const cardWidth=width*(banners.length>1?0.88:0.94);
 useEffect(()=>{
  let live=true;
  void AccessibilityInfo.isReduceMotionEnabled().then(value=>{if(live)setReducedMotion(value)}).catch(()=>{});
  const sub=AccessibilityInfo.addEventListener('reduceMotionChanged',value=>{if(live)setReducedMotion(value)});
  return ()=>{live=false;sub.remove()};
 },[]);
 useEffect(()=>{
  if(!automatic||reducedMotion||interacting||banners.length<2||!width)return;
  const timer=setInterval(()=>{
   const next=(index.current+1)%banners.length;
   index.current=next;
   const offset=next*(cardWidth+12);
   const rtl=Platform.OS==='web'&&document.documentElement.dir==='rtl';
   scroll.current?.scrollTo({x:Platform.OS==='web'&&rtl?-offset:offset,animated:true});
  },5000);
  return ()=>clearInterval(timer);
 },[automatic,reducedMotion,interacting,banners.length,width,cardWidth]);
 if(!banners.length)return null;
 return <View testID="customer-merchandising-banners" onLayout={e=>setWidth(e.nativeEvent.layout.width)}>
  {width>0?<ScrollView ref={scroll} horizontal showsHorizontalScrollIndicator={false}
   onScroll={e=>{index.current=Math.min(banners.length-1,Math.round(Math.abs(e.nativeEvent.contentOffset.x)/(cardWidth+12)))}}
   scrollEventThrottle={16} onTouchStart={()=>setInteracting(true)} onTouchEnd={()=>setInteracting(false)}
   onTouchCancel={()=>setInteracting(false)}
   tabIndex={Platform.OS==='web'?0:undefined}
   accessibilityLabel="إعلانات الرئيسية، اسحب لتصفح المزيد"
   snapToInterval={cardWidth+12} decelerationRate="fast"
   contentContainerStyle={{gap:12,paddingHorizontal:width*0.03,paddingVertical:4}}>
   {banners.map(banner=><View key={banner.id} style={{width:cardWidth}}>
    <HomeBanner banner={banner} uri={banner.image?imageUri(banner.id,banner.image.digest):undefined}
     onOpen={()=>onOpen(banner)}/>
   </View>)}
  </ScrollView>:null}
  {banners.length>1?<Pressable accessibilityRole="switch" accessibilityLabel="التبديل التلقائي لإعلانات الرئيسية"
   aria-checked={automatic&&!reducedMotion}
   accessibilityState={{checked:automatic&&!reducedMotion,disabled:reducedMotion}} disabled={reducedMotion}
   onPress={()=>setAutomatic(v=>!v)} style={{alignSelf:'flex-end',minHeight:36,justifyContent:'center',paddingHorizontal:8}}>
   <Body size="caption" color="muted">{reducedMotion?'متوقف لتقليل الحركة':automatic?'إيقاف التبديل التلقائي':'تشغيل التبديل التلقائي'}</Body>
  </Pressable>:null}
 </View>;
}
