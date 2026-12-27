import type {MerchandisingBanner} from '@bthwani/api-client';
import {useEffect,useRef,useState} from 'react';
import {AccessibilityInfo,Platform,Pressable,View,type ViewStyle} from 'react-native';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import {MarketplaceBanner} from './MarketplaceBanner';

const webTouchStyle={touchAction:'pan-y'} as unknown as ViewStyle;

export function MarketplaceBannerRail({banners,onOpen,imageUri}:{banners:MerchandisingBanner[];onOpen:(banner:MerchandisingBanner)=>void;imageUri?:(id:number,digest:string)=>string}){
 const theme=useDesignTheme();
 const [selected,setSelected]=useState<number>();
 const [paused,setPaused]=useState(false);
 const [reduceMotion,setReduceMotion]=useState(false);
 const touch=useRef<{x:number;y:number}|undefined>(undefined);
 const index=Math.max(0,banners.findIndex(banner=>banner.id===selected));
 const banner=banners[index];
 useEffect(()=>{
  let live=true;
  void AccessibilityInfo.isReduceMotionEnabled().then(value=>{if(live)setReduceMotion(value)}).catch(()=>{});
  const sub=AccessibilityInfo.addEventListener('reduceMotionChanged',value=>{if(live)setReduceMotion(value)});
  return ()=>{live=false;sub.remove()};
 },[]);
 useEffect(()=>{
  if(banners.length<=1||paused||reduceMotion)return;
  const timer=setInterval(()=>{
   setSelected(current=>{
    const currentIndex=Math.max(0,banners.findIndex(item=>item.id===current));
    return banners[(currentIndex+1)%banners.length]?.id;
   });
  },5000);
  return ()=>clearInterval(timer);
 },[banners,paused,reduceMotion]);
 if(!banner)return null;
 function move(delta:number){
  const next=banners[(index+delta+banners.length)%banners.length];
  if(next)setSelected(next.id);
 }
 return <View style={{gap:6}} testID="customer-merchandising-banners">
  <View style={Platform.OS==='web'?webTouchStyle:undefined} onTouchStart={event=>{
   setPaused(true);
   const point=event.nativeEvent.changedTouches?.[0]??event.nativeEvent;
   touch.current={x:point.pageX,y:point.pageY};
  }}
   onTouchEnd={event=>{
    const start=touch.current;touch.current=undefined;
    setPaused(false);
    if(!start)return;
    const point=event.nativeEvent.changedTouches?.[0]??event.nativeEvent;
    const dx=point.pageX-start.x,dy=point.pageY-start.y;
    if(Math.abs(dx)>=60&&Math.abs(dx)>Math.abs(dy))move(dx>0?1:-1);
   }} onTouchCancel={()=>{touch.current=undefined;setPaused(false)}}>
   <MarketplaceBanner banner={banner} onOpen={()=>onOpen(banner)}
    imageUri={banner.image&&imageUri?imageUri(banner.id,banner.image.digest):undefined} imageAlt={banner.image?.alt}/>
  </View>
  {banners.length>1?<View accessibilityRole="tablist" style={{flexDirection:'row',justifyContent:'center',alignItems:'center',gap:6}}>
   {banners.map((item,dotIndex)=><Pressable key={item.id} accessibilityRole="tab"
    accessibilityLabel={`عرض اللافتة ${dotIndex+1} من ${banners.length}`}
    accessibilityState={{selected:dotIndex===index}}
    onPress={()=>setSelected(item.id)}
    style={{width:dotIndex===index?18:6,height:6,borderRadius:3,
     backgroundColor:dotIndex===index?theme.accent:theme.border}}/>)}
  </View>:null}
 </View>;
}
