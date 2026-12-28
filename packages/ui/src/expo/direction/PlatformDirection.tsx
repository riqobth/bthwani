import {useLayoutEffect,type ReactNode} from 'react';
import {Platform} from 'react-native';

// Native direction is configured by expo-localization at build time.
// Web uses the document's native direction, inherited by all descendants.
export function PlatformDirection({children}:{children:ReactNode}){
 useLayoutEffect(()=>{
  if(Platform.OS==='web'&&typeof document!=='undefined'){
   document.documentElement.lang='ar';
   document.documentElement.dir='rtl';
  }
 },[]);
 return children;
}
