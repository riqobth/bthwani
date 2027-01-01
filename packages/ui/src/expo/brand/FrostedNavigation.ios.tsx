import {useEffect,useState,type ReactNode} from 'react';
import {AccessibilityInfo,View} from 'react-native';
import {GlassView,isGlassEffectAPIAvailable,isLiquidGlassAvailable} from 'expo-glass-effect';
import {elevation,radii,spacing,themes} from '@bthwani/design-system';
import {useDesignAppearance,useDesignTheme} from '../theme/provider';

export function FrostedNavigation({children,transparent=false}:{children:ReactNode;transparent?:boolean}){
 const t=useDesignTheme(),{scheme}=useDesignAppearance();
 const [reduced,setReduced]=useState(true);
 useEffect(()=>{
  let live=true;
  const subscription=AccessibilityInfo.addEventListener('reduceTransparencyChanged',value=>{if(live)setReduced(value)});
  void AccessibilityInfo.isReduceTransparencyEnabled().then(value=>{if(live)setReduced(value)},()=>{});
  return ()=>{live=false;subscription.remove()};
 },[]);
 const frame={borderRadius:radii.panel,padding:spacing.xs,borderWidth:1,borderColor:transparent?themes.dark.glassBorder:t.glassBorder};
 if(!reduced&&isGlassEffectAPIAvailable()&&isLiquidGlassAvailable()){
  return <GlassView glassEffectStyle="regular" colorScheme={transparent?'dark':scheme} style={frame}>{children}</GlassView>;
 }
 return <View style={[elevation.floating,frame,{backgroundColor:transparent?themes.dark.glassSurface:t.surface}]}>{children}</View>;
}
