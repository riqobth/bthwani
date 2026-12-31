import type {MerchandisingBanner} from '@bthwani/api-client';
import {useEffect,useRef,useState} from 'react';
import {AccessibilityInfo,Platform,Pressable,Text,View,type ViewStyle} from 'react-native';
import {useDesignTheme} from '@bthwani/ui/theme';
import {DiscoveryBanner} from './DiscoveryBanner';

const webTouchStyle={touchAction:'pan-y'} as unknown as ViewStyle;

export function DiscoveryBannerRail({banners,onOpen,imageUri}:{banners:MerchandisingBanner[];onOpen:(banner:MerchandisingBanner)=>void;imageUri?:(id:number,digest:string)=>string}){
 const theme=useDesignTheme();
 const [selected,setSelected]=useState<number>();
 const [userPaused,setUserPaused]=useState(false);
 const [focusPaused,setFocusPaused]=useState(false);
 const [hoverPaused,setHoverPaused]=useState(false);
 const [touchPaused,setTouchPaused]=useState(false);
 const [reduceMotion,setReduceMotion]=useState(false);
 const touch=useRef<{x:number;y:number}|undefined>(undefined);
 const interactionPaused=focusPaused||hoverPaused||touchPaused;
 const index=Math.max(0,banners.findIndex(banner=>banner.id===selected));
 const banner=banners[index];
 useEffect(()=>{
  let live=true;
  void AccessibilityInfo.isReduceMotionEnabled().then(value=>{if(live)setReduceMotion(value)}).catch(()=>{});
  const sub=AccessibilityInfo.addEventListener('reduceMotionChanged',value=>{if(live)setReduceMotion(value)});
  return ()=>{live=false;sub.remove()};
 },[]);
 useEffect(()=>{
  if(banners.length<=1||userPaused||interactionPaused||reduceMotion)return;
  const timer=setInterval(()=>{
   setSelected(current=>{
    const currentIndex=Math.max(0,banners.findIndex(item=>item.id===current));
    return banners[(currentIndex+1)%banners.length]?.id;
   });
  },5000);
  return ()=>clearInterval(timer);
 },[banners,userPaused,interactionPaused,reduceMotion]);
 if(!banner)return null;
 function move(delta:number){
  const next=banners[(index+delta+banners.length)%banners.length];
  if(next)setSelected(next.id);
 }
 return <View style={{gap:8}} testID="customer-merchandising-banners" onFocus={()=>setFocusPaused(true)}
  onBlur={()=>{
   const element=Platform.OS==='web'?document.querySelector('[data-testid="customer-merchandising-banners"]'):null;
   if(element&&element.contains(document.activeElement))return;
   setFocusPaused(false);
  }}
  onMouseEnter={()=>setHoverPaused(true)} onMouseLeave={()=>setHoverPaused(false)}>
  <View style={Platform.OS==='web'?webTouchStyle:undefined} onTouchStart={event=>{
   setTouchPaused(true);
   const point=event.nativeEvent.changedTouches?.[0]??event.nativeEvent;
   touch.current={x:point.pageX,y:point.pageY};
  }}
   onTouchEnd={event=>{
    const start=touch.current;touch.current=undefined;
    setTouchPaused(false);
    if(!start)return;
    const point=event.nativeEvent.changedTouches?.[0]??event.nativeEvent;
    const dx=point.pageX-start.x,dy=point.pageY-start.y;
    if(Math.abs(dx)>=60&&Math.abs(dx)>Math.abs(dy))move(dx<0?1:-1);
   }} onTouchCancel={()=>{touch.current=undefined;setTouchPaused(false)}}>
   <DiscoveryBanner banner={banner} onOpen={()=>onOpen(banner)}
    imageUri={banner.image&&imageUri?imageUri(banner.id,banner.image.digest):undefined} imageAlt={banner.image?.alt}/>
  </View>
  {banners.length>1?<View style={{flexDirection:'row',justifyContent:'center',alignItems:'center',gap:8,flexWrap:'wrap'}}>
   <Pressable accessibilityRole="button" accessibilityLabel="اللافتة السابقة" onPress={()=>move(-1)}
    style={{minWidth:36,minHeight:36,alignItems:'center',justifyContent:'center'}}><Text>›</Text></Pressable>
   <Pressable accessibilityRole="switch" accessibilityLabel="التبديل التلقائي للافتات" aria-checked={!userPaused&&!reduceMotion}
    accessibilityState={{checked:!userPaused&&!reduceMotion,disabled:reduceMotion}} disabled={reduceMotion}
    onPress={()=>setUserPaused(value=>!value)}
    style={{minHeight:36,alignItems:'center',justifyContent:'center',paddingHorizontal:8}}>
    <Text>{reduceMotion?'متوقف لتقليل الحركة':userPaused?'استئناف':'إيقاف تلقائي'}</Text>
   </Pressable>
   <View accessibilityLabel="اختيار اللافتة" style={{flexDirection:'row',justifyContent:'center',alignItems:'center',gap:2}}>
    {banners.map((item,dotIndex)=><Pressable key={item.id} accessibilityRole="button"
     accessibilityLabel={`عرض اللافتة ${dotIndex+1} من ${banners.length}`}
     accessibilityState={{selected:dotIndex===index}} aria-pressed={dotIndex===index}
     onPress={()=>setSelected(item.id)}
     style={{minWidth:36,minHeight:36,alignItems:'center',justifyContent:'center'}}>
     <View style={{width:dotIndex===index?18:10,height:10,borderRadius:5,
      backgroundColor:dotIndex===index?theme.accent:theme.border}}/>
    </Pressable>)}
   </View>
   <Pressable accessibilityRole="button" accessibilityLabel="اللافتة التالية" onPress={()=>move(1)}
    style={{minWidth:36,minHeight:36,alignItems:'center',justifyContent:'center'}}><Text>‹</Text></Pressable>
   <Text accessibilityLiveRegion="polite" accessibilityRole="text">اللافتة {index+1} من {banners.length}</Text>
  </View>:null}
 </View>;
}
