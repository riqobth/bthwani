import {createContext,useContext,useEffect,useState,type ReactNode} from 'react';
import {Platform,useColorScheme} from 'react-native';
import {useFonts} from 'expo-font';
import {themes,font,typography,type DesignTheme as Theme} from '@bthwani/design-tokens';

const fontAssets={
 [font.faces['400']]:require('@bthwani/brand/fonts/regular.ttf'),
 [font.faces['600']]:require('@bthwani/brand/fonts/semibold.ttf'),
 [font.faces['700']]:require('@bthwani/brand/fonts/bold.ttf'),
};
type Appearance='system'|'light'|'dark';
const DesignContext=createContext<{theme:Theme;fontsReady:boolean;appearance:Appearance;setAppearance:(mode:Appearance)=>void}|null>(null);
export function useDesignAppearance(){const {appearance,setAppearance}=useDesign();return {appearance,setAppearance};}
function useDesign(){
 const value=useContext(DesignContext);
 if(!value)throw new Error('Missing product ThemeProvider');
 return value;
}
export function useDesignTheme(){return useDesign().theme;}
export function useDesignTypography(){
 const {fontsReady}=useDesign();
 return (role:keyof typeof typography)=>{
  const {fontWeight,...metrics}=typography[role];
  return fontsReady?{...metrics,fontFamily:font.faces[fontWeight]}:typography[role];
 };
}
export function ThemeProvider({children,initialAppearance='system'}:{children:ReactNode;initialAppearance?:Appearance}){
 const scheme=useColorScheme();
 const [appearance,setAppearance]=useState<Appearance>(initialAppearance);
 const [fontsReady]=useFonts(fontAssets);
 useEffect(()=>{
  if(Platform.OS==='web'&&typeof document!=='undefined'){
   document.documentElement.lang='ar';
   document.documentElement.dir='rtl';
  }
 },[]);
 return <DesignContext.Provider value={{theme:(appearance==='system'?scheme:appearance)==='dark'?themes.dark:themes.light,fontsReady,appearance,setAppearance}}>{children}</DesignContext.Provider>;
}
