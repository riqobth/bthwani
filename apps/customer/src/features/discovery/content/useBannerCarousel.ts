import {useEffect,useRef,useState,type ComponentRef} from 'react';
import {AccessibilityInfo,AppState,Platform,ScrollView} from 'react-native';

export function useBannerCarousel(count:number,interval:number){
 const scroll=useRef<ComponentRef<typeof ScrollView>>(null);
 const index=useRef(0);
 const [stride,setStride]=useState(0);
 const [automatic,setAutomatic]=useState(true);
 const [reducedMotion,setReducedMotion]=useState(false);
 const [touching,setTouching]=useState(false);
 const [active,setActive]=useState(AppState.currentState!=='background'&&AppState.currentState!=='inactive');
 const [paused,setPaused]=useState(false);
 useEffect(()=>{
  let live=true;
  void AccessibilityInfo.isReduceMotionEnabled().then(value=>{if(live)setReducedMotion(value)}).catch(()=>{});
  const motion=AccessibilityInfo.addEventListener('reduceMotionChanged',value=>{if(live)setReducedMotion(value)});
  const state=AppState.addEventListener('change',value=>setActive(value==='active'));
  return ()=>{live=false;motion.remove();state.remove()};
 },[]);
 useEffect(()=>{
  if(!automatic||reducedMotion||touching||paused||!active||count<2||!stride)return;
  const timer=setInterval(()=>{
   const next=(index.current+1)%count;
   index.current=next;
   const offset=next*stride;
   const rtl=Platform.OS==='web'&&document.documentElement.dir==='rtl';
   scroll.current?.scrollTo({x:rtl?-offset:offset,animated:true});
  },interval);
  return ()=>clearInterval(timer);
 },[automatic,reducedMotion,touching,paused,active,count,stride,interval]);
 return {scroll,setStride,setPaused,canControl:count>1&&!reducedMotion,
  automatic:automatic&&!reducedMotion,toggle:()=>setAutomatic(value=>!value),
  scrollEvents:{
   onScroll:(e:{nativeEvent:{contentOffset:{x:number}}})=>{
    if(stride)index.current=Math.max(0,Math.min(count-1,Math.round(Math.abs(e.nativeEvent.contentOffset.x)/stride)));
   },
   onTouchStart:()=>setTouching(true),onTouchEnd:()=>setTouching(false),onTouchCancel:()=>setTouching(false),
   scrollEventThrottle:16,
  }};
}
